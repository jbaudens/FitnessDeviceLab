import Foundation
import Observation
import Combine

/// Outcome of a 1-tap Intervals.icu upload from the post-ride Session Summary screen.
public nonisolated enum IntervalsUploadResult: Equatable, Sendable {
    case uploaded(activityID: String)
    case failed(String)
}

@Observable
@MainActor
public class WorkoutPlayerViewModel {
    public var workoutManager: WorkoutSessionManager
    public var bluetoothManager: BluetoothManager
    public let settings: SettingsProvider
    
    public var recorderA: SessionRecorder
    public var recorderB: SessionRecorder
    public var controlSource: ControllableTrainer?
    
    public var chartPointsA: [Trackpoint] = []
    public var chartPointsB: [Trackpoint] = []
    
    public var showingStopConfirmation = false
    public var showingDiscardConfirmation = false
    public var showingComparison = false
    
    public var isSavingToHealthKit = false
    public var healthKitExportResult: HealthKitExportResult? = nil
    
    public var isUploadingToIntervals = false
    public var intervalsUploadResult: IntervalsUploadResult? = nil
    
    private var lastDownsampleTime: Date = .distantPast
    private let downsampleThreshold: TimeInterval = 1.0
    private let targetPointCount = 500
    private let defaults: UserDefaults
    private var suppressAutoAssign = false
    private let now: () -> Date
    private let historyStore: SessionHistoryStore?
    private let healthKitExporter: any HealthKitExporting
    private let intervalsClient: any IntervalsICUClientProtocol
    
    public var isHealthKitAvailable: Bool { healthKitExporter.isAvailable }
    public var isIntervalsConfigured: Bool { settings.isIntervalsConfigured }
    
    private enum SensorStorageKey {
        static let hrA = "com.fitnessdevicelab.sensor.hrA"
        static let powerA = "com.fitnessdevicelab.sensor.powerA"
        static let cadenceA = "com.fitnessdevicelab.sensor.cadenceA"
        static let hrB = "com.fitnessdevicelab.sensor.hrB"
        static let powerB = "com.fitnessdevicelab.sensor.powerB"
        static let cadenceB = "com.fitnessdevicelab.sensor.cadenceB"
        static let control = "com.fitnessdevicelab.sensor.control"
    }

    public init(
        workoutManager: WorkoutSessionManager,
        bluetoothManager: BluetoothManager,
        settings: SettingsProvider,
        defaults: UserDefaults = .standard,
        now: @escaping () -> Date = Date.init,
        historyStore: SessionHistoryStore? = nil,
        healthKitExporter: (any HealthKitExporting)? = nil,
        intervalsClient: (any IntervalsICUClientProtocol)? = nil
    ) {
        self.workoutManager = workoutManager
        self.bluetoothManager = bluetoothManager
        self.settings = settings
        self.defaults = defaults
        self.now = now
        self.historyStore = historyStore
        self.healthKitExporter = healthKitExporter ?? HealthKitManager.shared
        self.intervalsClient = intervalsClient ?? IntervalsICUService.shared
        self.recorderA = workoutManager.recorderA
        self.recorderB = workoutManager.recorderB
        
        setupDownsampling()
    }
    
    // MARK: - Downsampling Logic
    
    private func setupDownsampling() {
        withObservationTracking {
            _ = recorderA.trackpoints.count
            _ = recorderB.trackpoints.count
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.throttledDownsample()
                self.setupDownsampling()
            }
        }
    }
    
    internal func throttledDownsample() {
        // Immediately clear cached chart points when recorders are reset/emptied
        if recorderA.trackpoints.isEmpty && recorderB.trackpoints.isEmpty {
            chartPointsA = []
            chartPointsB = []
            lastDownsampleTime = .distantPast
            return
        }
        
        let currentTime = now()
        guard currentTime.timeIntervalSince(lastDownsampleTime) >= downsampleThreshold else { return }
        
        // We use a fixed time-based bucket approach for absolute stability.
        // As the workout grows, we increase the bucket duration (2s, 5s, 10s...)
        // but we only change it when we absolutely must to stay under targetPointCount.
        
        chartPointsA = downsample(recorderA.trackpoints, targetCount: targetPointCount)
        chartPointsB = downsample(recorderB.trackpoints, targetCount: targetPointCount)
        
        lastDownsampleTime = currentTime
    }
    
    internal func downsample(_ points: [Trackpoint], targetCount: Int) -> [Trackpoint] {
        guard points.count > targetCount, let firstTime = points.first?.time, let lastTime = points.last?.time else { return points }
        
        let totalDuration = lastTime.timeIntervalSince(firstTime)
        
        // Calculate a stable bucket duration (e.g. 1s, 2s, 5s, 10s, 30s, 60s)
        // This prevents the bucket size from "jittering" on every new point.
        let rawBucketDuration = totalDuration / Double(targetCount)
        let stableBucketDuration: TimeInterval
        if rawBucketDuration <= 1.0 { stableBucketDuration = 1.0 }
        else if rawBucketDuration <= 2.0 { stableBucketDuration = 2.0 }
        else if rawBucketDuration <= 5.0 { stableBucketDuration = 5.0 }
        else if rawBucketDuration <= 10.0 { stableBucketDuration = 10.0 }
        else if rawBucketDuration <= 30.0 { stableBucketDuration = 30.0 }
        else { stableBucketDuration = 60.0 }

        var result: [Trackpoint] = []
        result.reserveCapacity(Int(totalDuration / stableBucketDuration) + 2)
        
        var currentBucketStartTime = firstTime
        var bucket: [Trackpoint] = []
        
        for p in points {
            let offset = p.time.timeIntervalSince(currentBucketStartTime)
            
            if offset >= stableBucketDuration {
                // Close current bucket with unbiased mean values
                if let averaged = averageBucket(bucket) {
                    result.append(averaged)
                }
                
                // Start new bucket
                currentBucketStartTime += (floor(offset / stableBucketDuration) * stableBucketDuration)
                bucket = [p]
            } else {
                bucket.append(p)
            }
        }
        
        // Flush the final in-progress bucket
        if let averaged = averageBucket(bucket) {
            result.append(averaged)
        }
        
        // Always include the absolute last point so the live right edge stays current
        if let last = points.last, result.last?.id != last.id {
            result.append(last)
        }
        
        return result
    }
    
    /// Averages numeric telemetry across a time bucket so downsampled traces stay centered
    /// on workout intervals instead of shifting upward toward per-bucket noise peaks.
    private func averageBucket(_ bucket: [Trackpoint]) -> Trackpoint? {
        guard let first = bucket.first, let last = bucket.last else { return nil }
        guard bucket.count > 1 else { return first }
        
        var hrSum = 0, hrCount = 0
        var powerSum = 0, powerCount = 0
        var cadenceSum = 0, cadenceCount = 0
        var altitudeSum = 0.0, altitudeCount = 0
        var speedSum = 0.0, speedCount = 0
        var balanceSum = 0.0, balanceCount = 0
        var dfaSum = 0.0, dfaCount = 0
        
        for pt in bucket {
            if let hr = pt.hr { hrSum += hr; hrCount += 1 }
            if let pwr = pt.power { powerSum += pwr; powerCount += 1 }
            if let cad = pt.cadence { cadenceSum += cad; cadenceCount += 1 }
            if let alt = pt.altitude { altitudeSum += alt; altitudeCount += 1 }
            if let spd = pt.speed { speedSum += spd; speedCount += 1 }
            if let bal = pt.powerBalance { balanceSum += bal; balanceCount += 1 }
            if let dfa = pt.dfaAlpha1 { dfaSum += dfa; dfaCount += 1 }
        }
        
        let midpoint = first.time.addingTimeInterval(last.time.timeIntervalSince(first.time) / 2.0)
        return Trackpoint(
            id: first.id,
            time: midpoint,
            hr: hrCount > 0 ? Int(round(Double(hrSum) / Double(hrCount))) : nil,
            power: powerCount > 0 ? Int(round(Double(powerSum) / Double(powerCount))) : nil,
            cadence: cadenceCount > 0 ? Int(round(Double(cadenceSum) / Double(cadenceCount))) : nil,
            altitude: altitudeCount > 0 ? altitudeSum / Double(altitudeCount) : nil,
            speed: speedCount > 0 ? speedSum / Double(speedCount) : nil,
            powerBalance: balanceCount > 0 ? balanceSum / Double(balanceCount) : nil,
            dfaAlpha1: dfaCount > 0 ? dfaSum / Double(dfaCount) : nil
        )
    }
    
    // MARK: - Role-Specific Adaptor Lists for UI Pickers (Connected Only)
    
    public var availableHRSensors: [HeartRateSensor] {
        bluetoothManager.peripherals
            .filter { $0.isConnected }
            .compactMap { HeartRateSensor(peripheral: $0) }
    }
    
    public var availablePowerSensors: [PowerSensor] {
        bluetoothManager.peripherals
            .filter { $0.isConnected }
            .compactMap { PowerSensor(peripheral: $0) }
    }
    
    public var availableCadenceSensors: [CadenceSensor] {
        bluetoothManager.peripherals
            .filter { $0.isConnected }
            .compactMap { CadenceSensor(peripheral: $0) }
    }
    
    public var availableTrainers: [ControllableTrainer] {
        bluetoothManager.peripherals
            .filter { $0.isConnected }
            .compactMap { ControllableTrainer(peripheral: $0) }
    }
    
    // UI Helpers for Sources from Recorders
    public var hrA: HeartRateSensor? { recorderA.hrSource }
    public var powerA: PowerSensor? { recorderA.powerSource }
    public var cadenceA: CadenceSensor? { recorderA.cadenceSource }
    
    public var hrB: HeartRateSensor? { recorderB.hrSource }
    public var powerB: PowerSensor? { recorderB.powerSource }
    public var cadenceB: CadenceSensor? { recorderB.cadenceSource }
    
    // MARK: - Computed Properties for View
    
    public func deviceNames(recorder: SessionRecorder) -> String {
        let names = [
            recorder.hrSource?.name,
            recorder.powerSource?.name,
            recorder.cadenceSource?.name
        ].compactMap { $0 }
        
        let uniqueNames = Array(Set(names)).sorted()
        return uniqueNames.isEmpty ? "No Sensors" : uniqueNames.joined(separator: " + ")
    }
    
    public var isSummaryState: Bool {
        !workoutManager.exportedFiles.isEmpty && !workoutManager.isRecording
    }
    
    public var isActiveState: Bool {
        (workoutManager.isLoaded || workoutManager.isRecording) && !isSummaryState
    }
    
    /// True when at least one sensor (HR, Power, or Cadence) is assigned to either recorder.
    public var hasAnyAssignedSensor: Bool {
        recorderA.hasAnySensor || recorderB.hasAnySensor
    }
    
    // MARK: - Remembered Sensor Persistence & Smart Auto-Assignment
    
    /// Persists current sensor-to-role assignments so riders don't have to reconfigure on every launch.
    public func persistSensorSelections() {
        saveUUID(recorderA.hrSource?.id, forKey: SensorStorageKey.hrA)
        saveUUID(recorderA.powerSource?.id, forKey: SensorStorageKey.powerA)
        saveUUID(recorderA.cadenceSource?.id, forKey: SensorStorageKey.cadenceA)
        saveUUID(recorderB.hrSource?.id, forKey: SensorStorageKey.hrB)
        saveUUID(recorderB.powerSource?.id, forKey: SensorStorageKey.powerB)
        saveUUID(recorderB.cadenceSource?.id, forKey: SensorStorageKey.cadenceB)
        saveUUID(controlSource?.id, forKey: SensorStorageKey.control)
    }
    
    /// Restores remembered sensor assignments when matching peripherals connect, and auto-assigns
    /// unambiguous single sensors for Recorder A and Control Source.
    public func applyRememberedAndAutoAssignSensors() {
        guard !suppressAutoAssign else { return }
        
        // 1. Restore previously remembered roles if matching devices are currently connected
        if recorderA.hrSource == nil, let id = loadUUID(forKey: SensorStorageKey.hrA) {
            recorderA.hrSource = availableHRSensors.first(where: { $0.id == id })
        }
        if recorderA.powerSource == nil, let id = loadUUID(forKey: SensorStorageKey.powerA) {
            recorderA.powerSource = availablePowerSensors.first(where: { $0.id == id })
        }
        if recorderA.cadenceSource == nil, let id = loadUUID(forKey: SensorStorageKey.cadenceA) {
            recorderA.cadenceSource = availableCadenceSensors.first(where: { $0.id == id })
        }
        if recorderB.hrSource == nil, let id = loadUUID(forKey: SensorStorageKey.hrB) {
            recorderB.hrSource = availableHRSensors.first(where: { $0.id == id })
        }
        if recorderB.powerSource == nil, let id = loadUUID(forKey: SensorStorageKey.powerB) {
            recorderB.powerSource = availablePowerSensors.first(where: { $0.id == id })
        }
        if recorderB.cadenceSource == nil, let id = loadUUID(forKey: SensorStorageKey.cadenceB) {
            recorderB.cadenceSource = availableCadenceSensors.first(where: { $0.id == id })
        }
        if controlSource == nil, let id = loadUUID(forKey: SensorStorageKey.control) {
            controlSource = availableTrainers.first(where: { $0.id == id })
        }
        
        // 2. Smart auto-assignment for unambiguous single connected devices (Primary Set A + Control)
        if recorderA.hrSource == nil && availableHRSensors.count == 1 {
            recorderA.hrSource = availableHRSensors.first
        }
        if recorderA.powerSource == nil && availablePowerSensors.count == 1 {
            recorderA.powerSource = availablePowerSensors.first
        }
        if recorderA.cadenceSource == nil && availableCadenceSensors.count == 1 {
            recorderA.cadenceSource = availableCadenceSensors.first
        }
        if controlSource == nil && availableTrainers.count == 1 {
            controlSource = availableTrainers.first
        }
    }
    
    private func saveUUID(_ id: UUID?, forKey key: String) {
        if let id {
            defaults.set(id.uuidString, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
    
    private func loadUUID(forKey key: String) -> UUID? {
        defaults.string(forKey: key).flatMap(UUID.init(uuidString:))
    }
    
    // MARK: - Actions
    
    public func loadWorkout() {
        persistSensorSelections()
        workoutManager.startWorkout(recA: recorderA, recB: recorderB, control: controlSource)
    }
    
    /// Leaves the Session Summary screen while preserving exported `.fit` and `.tcx` files on disk
    /// and recording the completed session into History.
    public func completeSummary() {
        if let historyStore, !workoutManager.exportedFiles.isEmpty {
            let primaryRecorder = recorderA.hasAnySensor ? recorderA : recorderB
            let duration = workoutManager.laps.reduce(0.0) { $0 + $1.duration }
            let resolvedDuration = duration > 0 ? duration : workoutManager.workoutElapsedTime
            historyStore.recordSession(
                workoutName: workoutManager.selectedWorkout?.name ?? "Free Ride",
                startTime: workoutManager.sessionStartTime ?? primaryRecorder.trackpoints.first?.time ?? now(),
                durationSeconds: resolvedDuration,
                primaryMetrics: primaryRecorder.engine.calculatedMetrics,
                trackpointsA: recorderA.trackpoints,
                trackpointsB: recorderB.trackpoints,
                setADeviceNames: recorderA.hasAnySensor ? deviceNames(recorder: recorderA) : nil,
                setBDeviceNames: recorderB.hasAnySensor ? deviceNames(recorder: recorderB) : nil,
                exportedFiles: workoutManager.exportedFiles
            )
        }
        resetSummaryState()
    }
    
    /// Permanently deletes exported files from disk and returns to setup without logging to History.
    public func discardSession() {
        for url in workoutManager.exportedFiles {
            try? FileManager.default.removeItem(at: url)
        }
        resetSummaryState()
    }
    
    private func resetSummaryState() {
        workoutManager.exportedFiles = []
        healthKitExportResult = nil
        isSavingToHealthKit = false
        intervalsUploadResult = nil
        isUploadingToIntervals = false
        recorderA.prepare()
        recorderB.prepare()
        chartPointsA = []
        chartPointsB = []
        lastDownsampleTime = .distantPast
    }
    
    /// Saves the active Session Summary ride to Apple HealthKit (opt-in on iOS).
    public func saveCurrentSessionToHealthKit() async {
        guard !isSavingToHealthKit else { return }
        isSavingToHealthKit = true
        defer { isSavingToHealthKit = false }
        
        let primaryRecorder = recorderA.hasAnySensor ? recorderA : recorderB
        let points = primaryRecorder.trackpoints
        let start = workoutManager.sessionStartTime ?? points.first?.time ?? now()
        let end = points.last?.time ?? start.addingTimeInterval(max(1, workoutManager.workoutElapsedTime))
        let lapSum = workoutManager.laps.reduce(0.0) { $0 + $1.duration }
        let duration = lapSum > 0 ? lapSum : max(1, end.timeIntervalSince(start))
        let workKJ = SessionHistoryStore.computeWorkKJ(from: points)
        
        healthKitExportResult = await healthKitExporter.saveCyclingWorkout(
            startDate: start,
            endDate: end,
            durationSeconds: duration,
            distanceMeters: primaryRecorder.engine.calculatedMetrics.speed.distance,
            totalWorkKJ: workKJ,
            trackpoints: points
        )
    }
    
    /// Uploads the active Session Summary's primary `.FIT` (or `.TCX`) file directly to Intervals.icu.
    public func uploadCurrentSessionToIntervals() async {
        guard !isUploadingToIntervals else { return }
        guard let apiKey = settings.intervalsApiKey?.trimmingCharacters(in: .whitespacesAndNewlines),
              !apiKey.isEmpty else {
            intervalsUploadResult = .failed(IntervalsICUError.notConfigured.localizedDescription)
            return
        }
        
        let catalog = SessionExportFile.catalog(from: workoutManager.exportedFiles)
        guard let preferredFile = SessionExportFile.preferredGarminFile(from: catalog) else {
            intervalsUploadResult = .failed(IntervalsICUError.unreadableActivityFile.localizedDescription)
            return
        }
        
        isUploadingToIntervals = true
        defer { isUploadingToIntervals = false }
        
        let name = workoutManager.selectedWorkout?.name ?? "Free Ride"
        do {
            let receipt = try await intervalsClient.uploadActivity(
                fileURL: preferredFile.url,
                name: name,
                description: "Recorded with Fitness Device Lab",
                externalID: preferredFile.fileName,
                apiKey: apiKey,
                athleteID: settings.intervalsAthleteID
            )
            intervalsUploadResult = .uploaded(activityID: receipt.activityID)
        } catch {
            intervalsUploadResult = .failed(error.localizedDescription)
        }
    }
    
    public func clearAllSelections() {
        suppressAutoAssign = true
        recorderA.hrSource = nil
        recorderA.powerSource = nil
        recorderA.cadenceSource = nil
        
        recorderB.hrSource = nil
        recorderB.powerSource = nil
        recorderB.cadenceSource = nil
        
        controlSource = nil
        workoutManager.selectedWorkout = nil
        persistSensorSelections()
    }
    
    /// Re-enables smart auto-assignment (for example when new sensors connect).
    public func allowAutoAssignAgain() {
        suppressAutoAssign = false
    }
    
    public func formatDuration(_ interval: TimeInterval) -> String {
        let mins = Int(interval) / 60
        let secs = Int(interval) % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}
