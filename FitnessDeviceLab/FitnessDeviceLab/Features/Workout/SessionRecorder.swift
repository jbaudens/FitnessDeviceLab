import Foundation
import Observation

@Observable @MainActor
public class SessionRecorder {
    // MARK: - Active Logical Sources (Concrete Types for SwiftUI Picker Compatibility)
    public var hrSource: HeartRateSensor?
    public var powerSource: PowerSensor?
    public var cadenceSource: CadenceSensor?
    
    @ObservationIgnored
    public var hasAnySensor: Bool {
        hrSource != nil || powerSource != nil || cadenceSource != nil
    }
    
    public var isRecording: Bool = false
    
    public var trackpoints: [Trackpoint] = []
    public var latestPoint: Trackpoint?
    public let engine: DataFieldEngine
    
    private let settings: SettingsProvider
    private let exportDirectory: URL?
    private var simulatedSpeed: Double = 0.0
    private var lastPulseTime: Date? = nil
    
    public init(settings: SettingsProvider, exportDirectory: URL? = nil, now: @escaping () -> Date = Date.init) {
        self.settings = settings
        self.exportDirectory = exportDirectory
        self.engine = DataFieldEngine(settings: settings, now: now)
    }
    
    public func prepare() {
        trackpoints.removeAll()
        latestPoint = nil
        simulatedSpeed = 0.0
        lastPulseTime = nil
        engine.reset()
    }
    
    /// Brings virtual speed cleanly to zero (used on workout pause so riders start from rest on resume).
    public func resetSpeed() {
        simulatedSpeed = 0.0
        lastPulseTime = nil
        engine.currentSpeed = 0.0
    }
    
    public func pulse(time: Date, altitude: Double?, rrIntervals: [Double], lapStartTime: Date?, lapDuration: TimeInterval = 0) {
        let power = powerSource?.cyclingPower
        let totalWeight = settings.userWeight + Constants.Physics.defaultBikeWeight
        let dt: TimeInterval
        if let lastPulseTime {
            let raw = time.timeIntervalSince(lastPulseTime)
            dt = (raw > 0 && raw <= 10.0) ? raw : 1.0
        } else {
            dt = 1.0
        }
        lastPulseTime = time
        
        simulatedSpeed = PhysicsUtilities.stepSpeed(
            currentSpeed: simulatedSpeed,
            power: Double(power ?? 0),
            totalWeight: totalWeight,
            dt: dt
        )
        
        let pt = Trackpoint(
            time: time,
            hr: hrSource?.heartRate,
            power: power,
            cadence: cadenceSource?.cadence,
            altitude: altitude,
            speed: simulatedSpeed,
            powerBalance: powerSource?.powerBalance,
            dfaAlpha1: engine.hrvMetrics.dfaAlpha1,
            rrIntervals: rrIntervals
        )
        
        latestPoint = pt
        if isRecording {
            trackpoints.append(pt)
        }
        
        // Auto-update the engine (only accumulate session/lap aggregates while actively recording)
        engine.updateMetrics(
            from: trackpoints,
            latestPoint: pt,
            lapStartTime: lapStartTime,
            lapDuration: lapDuration,
            isRecording: isRecording
        )
    }
    
    public func stop(metadata: ExportMetadata, laps: [Lap] = []) throws -> [URL] {
        // Only export if we have at least one valid sensor assigned
        guard hrSource != nil || powerSource != nil || cadenceSource != nil else {
            return []
        }

        // and we actually recorded some sample data (at least one valid sample)
        guard trackpoints.contains(where: { $0.hr != nil || $0.power != nil || $0.cadence != nil }) else {
            throw AppError.export(.noDataToExport)
        }

        var files: [URL] = []

        let tcxExporter = TCXExporter()
        do {
            let tcx = try tcxExporter.encode(metadata: metadata, trackpoints: trackpoints, userWeight: settings.userWeight, laps: laps, outputDirectory: exportDirectory)
            files.append(tcx)
        } catch {
            print("TCX Encoding Error: \(error.localizedDescription)")
        }

        let fitEncoder = FitEncoder()
        do {
            let fitData = try fitEncoder.encode(
                trackpoints: trackpoints,
                laps: laps,
                hrSource: hrSource,
                powerSource: powerSource,
                userFTP: settings.userFTP,
                userWeight: settings.userWeight
            )
            let startTime = trackpoints.first?.time ?? Date()
            let filename = FileNameGenerator.generate(metadata: metadata, startTime: startTime, extension: "fit")
            guard let targetDirectory = exportDirectory ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
                throw AppError.export(.failedToGenerate("Unable to locate documents directory."))
            }
            let fileURL = targetDirectory.appendingPathComponent(filename)
            
            try fitData.write(to: fileURL, options: .atomic)
            files.append(fileURL)
        } catch {
            // Route the FIT error through the AppError system instead of swallowing it
            throw AppError.export(.failedToGenerate("FIT Encoding Error: \(error.localizedDescription)"))
        }

        return files
    }
}
