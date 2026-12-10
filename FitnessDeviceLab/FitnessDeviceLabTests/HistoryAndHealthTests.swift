import Testing
import Foundation
@testable import FitnessDeviceLab

@MainActor
private final class MockHealthKitExporter: HealthKitExporting {
    var isAvailable: Bool = true
    var nextResult: HealthKitExportResult = .saved
    private(set) var savedCallCount = 0
    private(set) var lastWorkKJ: Double?
    private(set) var lastTrackpointCount = 0
    
    func saveCyclingWorkout(
        startDate: Date,
        endDate: Date,
        durationSeconds: TimeInterval,
        distanceMeters: Double?,
        totalWorkKJ: Double?,
        trackpoints: [Trackpoint]
    ) async -> HealthKitExportResult {
        savedCallCount += 1
        lastWorkKJ = totalWorkKJ
        lastTrackpointCount = trackpoints.count
        return nextResult
    }
}

@Suite("Session History, Summary & HealthKit")
@MainActor
struct HistoryAndHealthTests {
    
    @Test func historyStorePersistsReloadsDualArchivesAndCleansUpOnDelete() throws {
        let tempDir = try makeTempExportDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        
        let fitFile = tempDir.appendingPathComponent("session_test.fit")
        try Data("fit".utf8).write(to: fitFile)
        
        let store = SessionHistoryStore(directory: tempDir)
        let start = Date(timeIntervalSince1970: 1_710_792_000)
        let ptsA = (0..<60).map { Trackpoint(time: start.addingTimeInterval(Double($0)), hr: 150, power: 250, cadence: 90, altitude: 1600) }
        let ptsB = (0..<60).map { Trackpoint(time: start.addingTimeInterval(Double($0)), hr: 149, power: 246, cadence: 89, altitude: 1600) }
        let (metrics, _) = DataFieldEngine.calculate(from: ptsA, settings: MetricsSettings(userFTP: 250, userWeight: 70, ftpAltitude: 0))
        
        let summary = store.recordSession(
            workoutName: "Threshold Test",
            startTime: start,
            durationSeconds: 60,
            primaryMetrics: metrics,
            trackpointsA: ptsA,
            trackpointsB: ptsB,
            setADeviceNames: "Stages SB20",
            setBDeviceNames: "Assioma",
            exportedFiles: [fitFile]
        )
        
        #expect(store.sessions.count == 1)
        #expect(summary.hasDualComparison == true)
        #expect(summary.workKJ != nil && (summary.workKJ ?? 0) >= 14.5)
        #expect(summary.seaLevelNP != nil && (summary.seaLevelNP ?? 0) > (summary.normalizedPower ?? 0))
        #expect(store.existingFileURLs(for: summary) == [fitFile])
        
        // Reload from disk -> index and dual trackpoint archive survive restart
        let reloaded = SessionHistoryStore(directory: tempDir)
        #expect(reloaded.sessions.count == 1)
        #expect(reloaded.sessions.first?.workoutName == "Threshold Test")
        
        let archive = reloaded.loadDualArchive(for: summary)
        #expect(archive?.pointsA.count == 60)
        #expect(archive?.pointsB.count == 60)
        #expect(archive?.labelA == "Stages SB20")
        
        // Deleting removes index entry, archive file, and exported .fit file
        reloaded.delete(summary)
        #expect(reloaded.sessions.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: fitFile.path))
        #expect(reloaded.loadDualArchive(for: summary) == nil)
    }
    
    @Test func workoutPlayerRecordsHistoryOnCompleteSummaryNotOnDiscardAndExportsHealthKit() async throws {
        let tempDir = try makeTempExportDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let (defaults, suiteName) = makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        
        let settings = MockSettingsProvider()
        let errorManager = ErrorManager()
        let manager = WorkoutSessionManager(
            settings: settings,
            locationProvider: MockLocationProvider(),
            sessionTimer: SessionTimer(autoStartSystemTimer: false),
            recorderA: SessionRecorder(settings: settings),
            recorderB: SessionRecorder(settings: settings),
            errorManager: errorManager
        )
        let bluetooth = BluetoothManager(settings: settings, errorManager: errorManager, driver: MockBluetoothDriver())
        let historyStore = SessionHistoryStore(directory: tempDir)
        let healthKit = MockHealthKitExporter()
        
        let vm = WorkoutPlayerViewModel(
            workoutManager: manager,
            bluetoothManager: bluetooth,
            settings: settings,
            defaults: defaults,
            historyStore: historyStore,
            healthKitExporter: healthKit
        )
        
        let trainer = MockTrainer(name: "Smart Bike")
        vm.recorderA.powerSource = PowerSensor(peripheral: trainer)
        let start = Date(timeIntervalSince1970: 1_710_792_000)
        vm.recorderA.trackpoints = (0..<20).map { Trackpoint(time: start.addingTimeInterval(Double($0)), hr: 145, power: 200) }
        
        let exportedFile = tempDir.appendingPathComponent("kept.fit")
        try Data("fit".utf8).write(to: exportedFile)
        manager.exportedFiles = [exportedFile]
        
        // Save to HealthKit
        await vm.saveCurrentSessionToHealthKit()
        #expect(healthKit.savedCallCount == 1)
        #expect(healthKit.lastTrackpointCount == 20)
        #expect((healthKit.lastWorkKJ ?? 0) >= 3.8)
        #expect(vm.healthKitExportResult == .saved)
        
        // Complete summary records session in History and preserves file
        vm.completeSummary()
        #expect(historyStore.sessions.count == 1)
        #expect(FileManager.default.fileExists(atPath: exportedFile.path))
        
        // Discard deletes file and does NOT add another History record
        let discardedFile = tempDir.appendingPathComponent("discarded.fit")
        try Data("fit".utf8).write(to: discardedFile)
        manager.exportedFiles = [discardedFile]
        vm.discardSession()
        #expect(historyStore.sessions.count == 1)
        #expect(!FileManager.default.fileExists(atPath: discardedFile.path))
    }
}
