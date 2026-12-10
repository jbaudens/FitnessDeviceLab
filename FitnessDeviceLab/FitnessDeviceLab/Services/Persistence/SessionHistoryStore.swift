import Foundation
import Observation

/// Persistent summary of a completed workout session stored for the History tab.
nonisolated public struct RecordedSessionSummary: Codable, Identifiable, Sendable, Equatable {
    public let id: UUID
    public let workoutName: String
    public let startTime: Date
    public let durationSeconds: TimeInterval
    public let distanceMeters: Double?
    public let workKJ: Double?
    public let avgPower: Double?
    public let normalizedPower: Double?
    public let seaLevelAvgPower: Double?
    public let seaLevelNP: Double?
    public let intensityFactor: Double?
    public let tss: Double?
    public let avgHR: Double?
    public let maxHR: Int?
    public let setADeviceNames: String?
    public let setBDeviceNames: String?
    public let hasDualComparison: Bool
    public let exportedFilePaths: [String]
    public let dualArchiveFileName: String?
    
    public init(
        id: UUID = UUID(),
        workoutName: String,
        startTime: Date,
        durationSeconds: TimeInterval,
        distanceMeters: Double? = nil,
        workKJ: Double? = nil,
        avgPower: Double? = nil,
        normalizedPower: Double? = nil,
        seaLevelAvgPower: Double? = nil,
        seaLevelNP: Double? = nil,
        intensityFactor: Double? = nil,
        tss: Double? = nil,
        avgHR: Double? = nil,
        maxHR: Int? = nil,
        setADeviceNames: String? = nil,
        setBDeviceNames: String? = nil,
        hasDualComparison: Bool = false,
        exportedFilePaths: [String] = [],
        dualArchiveFileName: String? = nil
    ) {
        self.id = id
        self.workoutName = workoutName
        self.startTime = startTime
        self.durationSeconds = durationSeconds
        self.distanceMeters = distanceMeters
        self.workKJ = workKJ
        self.avgPower = avgPower
        self.normalizedPower = normalizedPower
        self.seaLevelAvgPower = seaLevelAvgPower
        self.seaLevelNP = seaLevelNP
        self.intensityFactor = intensityFactor
        self.tss = tss
        self.avgHR = avgHR
        self.maxHR = maxHR
        self.setADeviceNames = setADeviceNames
        self.setBDeviceNames = setBDeviceNames
        self.hasDualComparison = hasDualComparison
        self.exportedFilePaths = exportedFilePaths
        self.dualArchiveFileName = dualArchiveFileName
    }
}

/// Archived Set A / Set B trackpoints allowing past dual-sensor sessions to be re-opened in Dual Power Lab.
nonisolated public struct DualTrackpointArchive: Codable, Sendable {
    public let pointsA: [Trackpoint]
    public let pointsB: [Trackpoint]
    public let labelA: String
    public let labelB: String
    
    public init(pointsA: [Trackpoint], pointsB: [Trackpoint], labelA: String, labelB: String) {
        self.pointsA = pointsA
        self.pointsB = pointsB
        self.labelA = labelA
        self.labelB = labelB
    }
}

/// Persists completed session summaries and optional dual-sensor comparison archives on disk.
@Observable
@MainActor
public final class SessionHistoryStore {
    public static let shared = SessionHistoryStore()
    
    public private(set) var sessions: [RecordedSessionSummary] = []
    
    private let baseDirectory: URL
    private let indexFileURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    
    public init(directory: URL? = nil) {
        let dir: URL
        if let directory {
            dir = directory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            dir = appSupport.appendingPathComponent("FitnessDeviceLab/History", isDirectory: true)
        }
        self.baseDirectory = dir
        self.indexFileURL = dir.appendingPathComponent("sessions.json")
        
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc
        
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec
        
        loadSessions()
    }
    
    /// Records a completed session into History, archiving dual-sensor trackpoints when both sets have data.
    @discardableResult
    public func recordSession(
        workoutName: String,
        startTime: Date,
        durationSeconds: TimeInterval,
        primaryMetrics: AggregatedMetrics,
        trackpointsA: [Trackpoint],
        trackpointsB: [Trackpoint],
        setADeviceNames: String?,
        setBDeviceNames: String?,
        exportedFiles: [URL]
    ) -> RecordedSessionSummary {
        let id = UUID()
        let hasDual = !trackpointsA.isEmpty && !trackpointsB.isEmpty
        var archiveFileName: String? = nil
        
        if hasDual {
            let fileName = "dual_\(id.uuidString).json"
            let archive = DualTrackpointArchive(
                pointsA: trackpointsA,
                pointsB: trackpointsB,
                labelA: setADeviceNames ?? "Set A",
                labelB: setBDeviceNames ?? "Set B"
            )
            if saveDualArchive(archive, fileName: fileName) {
                archiveFileName = fileName
            }
        }
        
        let primaryTrackpoints = !trackpointsA.isEmpty ? trackpointsA : trackpointsB
        let totalWorkKJ = Self.computeWorkKJ(from: primaryTrackpoints)
        
        let summary = RecordedSessionSummary(
            id: id,
            workoutName: workoutName,
            startTime: startTime,
            durationSeconds: durationSeconds,
            distanceMeters: primaryMetrics.speed.distance,
            workKJ: totalWorkKJ,
            avgPower: primaryMetrics.standard.avgPower,
            normalizedPower: primaryMetrics.standard.normalizedPower,
            seaLevelAvgPower: primaryMetrics.seaLevel.avgPower,
            seaLevelNP: primaryMetrics.seaLevel.normalizedPower,
            intensityFactor: primaryMetrics.standard.intensityFactor,
            tss: primaryMetrics.standard.tss,
            avgHR: primaryMetrics.hr.avg,
            maxHR: primaryMetrics.hr.max,
            setADeviceNames: setADeviceNames,
            setBDeviceNames: setBDeviceNames,
            hasDualComparison: archiveFileName != nil,
            exportedFilePaths: exportedFiles.map(\.path),
            dualArchiveFileName: archiveFileName
        )
        
        sessions.insert(summary, at: 0)
        persistIndex()
        return summary
    }
    
    /// Returns all exported `.fit`/`.tcx` URLs for a session that still exist on disk.
    public func existingFileURLs(for session: RecordedSessionSummary) -> [URL] {
        session.exportedFilePaths
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }
    
    /// Loads archived Set A & Set B trackpoints for re-opening Dual Power Lab.
    public func loadDualArchive(for session: RecordedSessionSummary) -> DualTrackpointArchive? {
        guard let fileName = session.dualArchiveFileName else { return nil }
        let url = baseDirectory.appendingPathComponent(fileName)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(DualTrackpointArchive.self, from: data)
    }
    
    /// Removes a session from History along with its comparison archive and exported files.
    public func delete(_ session: RecordedSessionSummary) {
        sessions.removeAll { $0.id == session.id }
        for path in session.exportedFilePaths {
            try? FileManager.default.removeItem(atPath: path)
        }
        if let archiveName = session.dualArchiveFileName {
            let archiveURL = baseDirectory.appendingPathComponent(archiveName)
            try? FileManager.default.removeItem(at: archiveURL)
        }
        persistIndex()
    }
    
    /// Deletes a recorded session matching its ID (e.g., if discarded from Session Summary).
    public func delete(id: UUID) {
        guard let session = sessions.first(where: { $0.id == id }) else { return }
        delete(session)
    }
    
    /// Computes mechanical work in kilojoules (kJ) from 1Hz/variable-dt trackpoints.
    nonisolated public static func computeWorkKJ(from trackpoints: [Trackpoint]) -> Double? {
        let powerPoints = trackpoints.filter { ($0.power ?? 0) > 0 }
        guard !powerPoints.isEmpty else { return nil }
        var joules = 0.0
        for i in 0..<trackpoints.count {
            let watts = Double(max(0, trackpoints[i].power ?? 0))
            let dt: Double
            if i > 0 {
                let raw = trackpoints[i].time.timeIntervalSince(trackpoints[i - 1].time)
                dt = (raw > 0 && raw < 10) ? raw : 0
            } else {
                dt = 1.0
            }
            joules += watts * dt
        }
        return joules > 0 ? joules / 1000.0 : nil
    }
    
    // MARK: - Persistence Helpers
    
    private func loadSessions() {
        guard FileManager.default.fileExists(atPath: indexFileURL.path),
              let data = try? Data(contentsOf: indexFileURL),
              let decoded = try? decoder.decode([RecordedSessionSummary].self, from: data) else {
            sessions = []
            return
        }
        sessions = decoded.sorted { $0.startTime > $1.startTime }
    }
    
    private func persistIndex() {
        do {
            try FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
            let data = try encoder.encode(sessions)
            try data.write(to: indexFileURL, options: .atomic)
        } catch {
            print("Failed to persist session history: \(error)")
        }
    }
    
    private func saveDualArchive(_ archive: DualTrackpointArchive, fileName: String) -> Bool {
        do {
            try FileManager.default.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
            let data = try encoder.encode(archive)
            try data.write(to: baseDirectory.appendingPathComponent(fileName), options: .atomic)
            return true
        } catch {
            return false
        }
    }
}
