import Foundation
import Observation
import SwiftUI

/// Persists the athlete's structured workout library atomically in Application Support (`workouts.json`),
/// with automatic one-time migration from legacy `UserDefaults` storage.
@Observable
public class WorkoutRepository {
    public static let shared = WorkoutRepository()
    
    private let storageKey: String
    private let userDefaults: UserDefaults
    private let fileURL: URL?
    private(set) public var allWorkouts: [StructuredWorkout] = []
    
    public var workoutsByZone: [WorkoutZone: [StructuredWorkout]] {
        Dictionary(grouping: allWorkouts) { $0.primaryZone }
    }
    
    private nonisolated static func defaultStorageURL() -> URL? {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return appSupport
            .appendingPathComponent("FitnessDeviceLab", isDirectory: true)
            .appendingPathComponent("workouts.json")
    }
    
    private init(
        storageKey: String = "com.fitnessdevicelab.workouts",
        userDefaults: UserDefaults = .standard,
        fileURL: URL? = WorkoutRepository.defaultStorageURL()
    ) {
        self.storageKey = storageKey
        self.userDefaults = userDefaults
        self.fileURL = fileURL
        loadWorkouts()
    }
    
    /// Legacy UserDefaults-backed factory kept for isolated test suites.
    internal static func createForTesting(storageKey: String, userDefaults: UserDefaults) -> WorkoutRepository {
        return WorkoutRepository(storageKey: storageKey, userDefaults: userDefaults, fileURL: nil)
    }
    
    /// File-backed factory for testing atomic JSON persistence and legacy `UserDefaults` migration.
    internal static func createForTesting(
        fileURL: URL,
        legacyStorageKey: String = "com.fitnessdevicelab.workouts",
        userDefaults: UserDefaults = .standard
    ) -> WorkoutRepository {
        return WorkoutRepository(storageKey: legacyStorageKey, userDefaults: userDefaults, fileURL: fileURL)
    }
    
    // MARK: - CRUD Operations
    
    public func add(_ workout: StructuredWorkout) {
        allWorkouts.append(workout)
        saveWorkouts()
    }
    
    public func update(_ workout: StructuredWorkout) {
        if let index = allWorkouts.firstIndex(where: { $0.id == workout.id }) {
            allWorkouts[index] = workout
            saveWorkouts()
        }
    }
    
    public func delete(_ workout: StructuredWorkout) {
        allWorkouts.removeAll(where: { $0.id == workout.id })
        saveWorkouts()
    }
    
    public func delete(at offsets: IndexSet) {
        allWorkouts.remove(atOffsets: offsets)
        saveWorkouts()
    }
    
    // MARK: - Persistence
    
    private func loadWorkouts() {
        if let fileURL {
            loadFromFileOrMigrate(fileURL: fileURL)
            return
        }
        
        if let data = userDefaults.data(forKey: storageKey) {
            do {
                let decoded = try JSONDecoder().decode([StructuredWorkout].self, from: data)
                self.allWorkouts = decoded.sorted { $0.name < $1.name }
            } catch {
                seedDefaultWorkouts()
            }
        } else {
            seedDefaultWorkouts()
        }
    }
    
    private func loadFromFileOrMigrate(fileURL: URL) {
        if FileManager.default.fileExists(atPath: fileURL.path) {
            do {
                let data = try Data(contentsOf: fileURL)
                let decoded = try JSONDecoder().decode([StructuredWorkout].self, from: data)
                self.allWorkouts = decoded.sorted { $0.name < $1.name }
                return
            } catch {
                seedDefaultWorkouts()
                return
            }
        }
        
        // One-time migration from legacy UserDefaults storage
        if let legacyData = userDefaults.data(forKey: storageKey) {
            do {
                let decoded = try JSONDecoder().decode([StructuredWorkout].self, from: legacyData)
                self.allWorkouts = decoded.sorted { $0.name < $1.name }
                if writeToFile(fileURL: fileURL) {
                    userDefaults.removeObject(forKey: storageKey)
                }
                return
            } catch {
                seedDefaultWorkouts()
                return
            }
        }
        
        seedDefaultWorkouts()
    }
    
    private func saveWorkouts() {
        if let fileURL {
            _ = writeToFile(fileURL: fileURL)
            return
        }
        
        do {
            let encoded = try JSONEncoder().encode(allWorkouts)
            userDefaults.set(encoded, forKey: storageKey)
        } catch {
            print("Error encoding workouts: \(error)")
        }
    }
    
    @discardableResult
    private func writeToFile(fileURL: URL) -> Bool {
        do {
            let directory = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let encoded = try encoder.encode(allWorkouts)
            try encoded.write(to: fileURL, options: .atomic)
            return true
        } catch {
            print("Error writing workouts file: \(error)")
            return false
        }
    }
    
    private func seedDefaultWorkouts() {
        self.allWorkouts = DefaultWorkouts.all.sorted { $0.name < $1.name }
        saveWorkouts()
    }
}
