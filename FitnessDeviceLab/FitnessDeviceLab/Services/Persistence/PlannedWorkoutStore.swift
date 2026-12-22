import Foundation
import Observation

/// Persists downloaded Intervals.icu planned workouts locally so the Calendar view works offline.
@Observable
@MainActor
public final class PlannedWorkoutStore {
    public static let shared = PlannedWorkoutStore()
    
    public private(set) var plannedWorkouts: [IntervalsPlannedWorkout] = []
    public private(set) var lastSyncedAt: Date?
    
    private let fileURL: URL?
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    
    private nonisolated struct Snapshot: Codable, Sendable {
        let workouts: [IntervalsPlannedWorkout]
        let lastSyncedAt: Date?
    }
    
    private nonisolated static func defaultStorageURL() -> URL? {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return appSupport
            .appendingPathComponent("FitnessDeviceLab", isDirectory: true)
            .appendingPathComponent("intervals_planned.json")
    }
    
    public init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? Self.defaultStorageURL()
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc
        
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec
        
        loadFromDisk()
    }
    
    /// Merges freshly synced workouts for `[startDayKey...endDayKey]` into the cache while keeping cached items outside that range.
    public func replaceWorkouts(
        _ incoming: [IntervalsPlannedWorkout],
        inDayRange startDayKey: String,
        to endDayKey: String,
        syncedAt: Date = Date()
    ) {
        let preserved = plannedWorkouts.filter { $0.dayKey < startDayKey || $0.dayKey > endDayKey }
        var byID: [Int: IntervalsPlannedWorkout] = [:]
        for workout in preserved {
            byID[workout.id] = workout
        }
        for workout in incoming {
            byID[workout.id] = workout
        }
        plannedWorkouts = byID.values.sorted { lhs, rhs in
            if lhs.dayKey != rhs.dayKey { return lhs.dayKey < rhs.dayKey }
            if lhs.startDateLocal != rhs.startDateLocal { return lhs.startDateLocal < rhs.startDateLocal }
            return lhs.id < rhs.id
        }
        lastSyncedAt = syncedAt
        persistToDisk()
    }
    
    /// Updates a single cached planned workout (for example after lazily downloading its `.zwo` file).
    public func update(_ workout: IntervalsPlannedWorkout) {
        if let idx = plannedWorkouts.firstIndex(where: { $0.id == workout.id }) {
            plannedWorkouts[idx] = workout
            persistToDisk()
        }
    }
    
    public func clear() {
        plannedWorkouts = []
        lastSyncedAt = nil
        persistToDisk()
    }
    
    // MARK: - Persistence
    
    private func loadFromDisk() {
        guard let fileURL,
              FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL),
              let snapshot = try? decoder.decode(Snapshot.self, from: data) else {
            return
        }
        plannedWorkouts = snapshot.workouts
        lastSyncedAt = snapshot.lastSyncedAt
    }
    
    private func persistToDisk() {
        guard let fileURL else { return }
        do {
            let dir = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let snapshot = Snapshot(workouts: plannedWorkouts, lastSyncedAt: lastSyncedAt)
            let data = try encoder.encode(snapshot)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            print("Failed to persist Intervals.icu planned workouts: \(error)")
        }
    }
}
