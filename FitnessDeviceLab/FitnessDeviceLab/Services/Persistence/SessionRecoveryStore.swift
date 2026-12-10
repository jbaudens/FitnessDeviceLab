import Foundation

/// Serializable snapshot of an in-progress workout saved periodically to protect against crashes or OS termination.
nonisolated public struct SessionRecoverySnapshot: Codable, Sendable {
    public let workoutName: String
    public let startTime: Date
    public let savedAt: Date
    public let laps: [Lap]
    public let trackpointsA: [Trackpoint]
    public let trackpointsB: [Trackpoint]
    public let powerMeterNameA: String?
    public let hrmNameA: String?
    public let powerMeterNameB: String?
    public let hrmNameB: String?
    public let userFTP: Double
    public let userWeight: Double
    
    public init(
        workoutName: String,
        startTime: Date,
        savedAt: Date = Date(),
        laps: [Lap],
        trackpointsA: [Trackpoint],
        trackpointsB: [Trackpoint],
        powerMeterNameA: String? = nil,
        hrmNameA: String? = nil,
        powerMeterNameB: String? = nil,
        hrmNameB: String? = nil,
        userFTP: Double,
        userWeight: Double
    ) {
        self.workoutName = workoutName
        self.startTime = startTime
        self.savedAt = savedAt
        self.laps = laps
        self.trackpointsA = trackpointsA
        self.trackpointsB = trackpointsB
        self.powerMeterNameA = powerMeterNameA
        self.hrmNameA = hrmNameA
        self.powerMeterNameB = powerMeterNameB
        self.hrmNameB = hrmNameB
        self.userFTP = userFTP
        self.userWeight = userWeight
    }
    
    public var hasData: Bool {
        let hasA = trackpointsA.contains(where: { $0.hr != nil || $0.power != nil || $0.cadence != nil })
        let hasB = trackpointsB.contains(where: { $0.hr != nil || $0.power != nil || $0.cadence != nil })
        return hasA || hasB
    }
    
    public var totalTrackpoints: Int {
        max(trackpointsA.count, trackpointsB.count)
    }
    
    public var durationSeconds: TimeInterval {
        let lapSum = laps.reduce(0.0) { $0 + $1.activeDuration }
        if lapSum > 0 { return lapSum }
        let points = trackpointsA.count >= trackpointsB.count ? trackpointsA : trackpointsB
        guard let first = points.first?.time, let last = points.last?.time else { return 0 }
        return max(0, last.timeIntervalSince(first))
    }
}

/// Actor-isolated disk store for periodic in-ride checkpoints and crash recovery export.
public actor SessionRecoveryStore {
    public static let shared = SessionRecoveryStore()
    
    private let fileURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    
    public init(directory: URL? = nil, filename: String = "active_session_recovery.json") {
        let baseDir: URL
        if let directory {
            baseDir = directory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            baseDir = appSupport.appendingPathComponent("FitnessDeviceLab/Recovery", isDirectory: true)
        }
        self.fileURL = baseDir.appendingPathComponent(filename)
        
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc
        
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec
    }
    
    /// Atomically persists a recovery checkpoint to disk.
    public func save(_ snapshot: SessionRecoverySnapshot) throws {
        let parent = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let data = try encoder.encode(snapshot)
        try data.write(to: fileURL, options: .atomic)
    }
    
    /// Loads a pending recovery snapshot if one exists and contains recorded telemetry.
    public func load() -> SessionRecoverySnapshot? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        do {
            let data = try Data(contentsOf: fileURL)
            let snapshot = try decoder.decode(SessionRecoverySnapshot.self, from: data)
            return snapshot.hasData ? snapshot : nil
        } catch {
            return nil
        }
    }
    
    /// Removes any stored recovery checkpoint from disk.
    public func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }
    
    /// Exports `.tcx` and `.fit` files from a recovered snapshot and clears the checkpoint upon success.
    @MainActor
    public func exportRecoveredFiles(from snapshot: SessionRecoverySnapshot, outputDirectory: URL? = nil) async throws -> [URL] {
        var files: [URL] = []
        let hasA = snapshot.trackpointsA.contains(where: { $0.hr != nil || $0.power != nil || $0.cadence != nil })
        let hasB = snapshot.trackpointsB.contains(where: { $0.hr != nil || $0.power != nil || $0.cadence != nil })
        let bothActive = hasA && hasB
        
        let targetDir = outputDirectory ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        guard let targetDir else {
            throw AppError.export(.failedToGenerate("Unable to locate documents directory."))
        }
        
        let tcxExporter = TCXExporter()
        let fitEncoder = FitEncoder()
        
        if hasA {
            let metaA = ExportMetadata(
                workoutName: snapshot.workoutName,
                powerMeterName: snapshot.powerMeterNameA,
                hrmName: snapshot.hrmNameA,
                setLabel: bothActive ? "SetA" : nil
            )
            if let tcx = try? tcxExporter.encode(
                metadata: metaA,
                trackpoints: snapshot.trackpointsA,
                userWeight: snapshot.userWeight,
                laps: snapshot.laps,
                outputDirectory: targetDir
            ) {
                files.append(tcx)
            }
            let fitData = try fitEncoder.encode(
                trackpoints: snapshot.trackpointsA,
                laps: snapshot.laps,
                hrSource: nil,
                powerSource: nil,
                userFTP: snapshot.userFTP,
                userWeight: snapshot.userWeight
            )
            let fitName = FileNameGenerator.generate(
                metadata: metaA,
                startTime: snapshot.trackpointsA.first?.time ?? snapshot.startTime,
                extension: "fit"
            )
            let fitURL = targetDir.appendingPathComponent(fitName)
            try fitData.write(to: fitURL, options: .atomic)
            files.append(fitURL)
        }
        
        if hasB {
            let metaB = ExportMetadata(
                workoutName: snapshot.workoutName,
                powerMeterName: snapshot.powerMeterNameB,
                hrmName: snapshot.hrmNameB,
                setLabel: bothActive ? "SetB" : nil
            )
            if let tcx = try? tcxExporter.encode(
                metadata: metaB,
                trackpoints: snapshot.trackpointsB,
                userWeight: snapshot.userWeight,
                laps: snapshot.laps,
                outputDirectory: targetDir
            ) {
                files.append(tcx)
            }
            let fitData = try fitEncoder.encode(
                trackpoints: snapshot.trackpointsB,
                laps: snapshot.laps,
                hrSource: nil,
                powerSource: nil,
                userFTP: snapshot.userFTP,
                userWeight: snapshot.userWeight
            )
            let fitName = FileNameGenerator.generate(
                metadata: metaB,
                startTime: snapshot.trackpointsB.first?.time ?? snapshot.startTime,
                extension: "fit"
            )
            let fitURL = targetDir.appendingPathComponent(fitName)
            try fitData.write(to: fitURL, options: .atomic)
            files.append(fitURL)
        }
        
        if files.isEmpty {
            throw AppError.export(.noDataToExport)
        }
        
        await clear()
        return files
    }
}
