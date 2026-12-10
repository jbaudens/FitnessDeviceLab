import Testing
import Foundation
import FITSwiftSDK
@testable import FitnessDeviceLab

@Suite("FIT Completeness & Crash Recovery")
@MainActor
struct FitAndRecoveryTests {
    
    // MARK: - Complete FIT Export (HRV, NP/IF/TSS, Work, Calories, Active Timer)
    
    @Test func fitEncoderWritesHRVNormalizedPowerIFTSSTotalWorkCaloriesAndActiveTimer() throws {
        let start = Date(timeIntervalSince1970: 1_710_792_000)
        // 60 seconds @ 250W -> totalWork ~ 15,000 J (15 kcal), NP = 250W, IF = 1.0, TSS ~ 1.67
        var trackpoints: [Trackpoint] = []
        for i in 0..<60 {
            let rr: [Double] = (i == 10)
                ? [0.62, 0.63, 0.61, 0.64, 0.60, 0.65] // 6 intervals -> 2 HrvMesgs (5 + 1)
                : (i == 20 ? [0.05, 0.72, 4.5] : [])   // filters out-of-range outliers (<0.2 or >3.0)
            trackpoints.append(Trackpoint(
                time: start.addingTimeInterval(Double(i)),
                hr: 150,
                power: 250,
                cadence: 90,
                altitude: 1600,
                rrIntervals: rr
            ))
        }
        
        var lap1 = Lap(index: 0, startTime: start, type: .work)
        lap1.endTime = start.addingTimeInterval(40)
        lap1.activeDuration = 40
        var lap2 = Lap(index: 1, startTime: start.addingTimeInterval(40), type: .recovery)
        lap2.endTime = start.addingTimeInterval(60)
        lap2.activeDuration = 20
        
        let encoder = FitEncoder()
        let data = try encoder.encode(
            trackpoints: trackpoints,
            laps: [lap1, lap2],
            hrSource: nil,
            powerSource: nil,
            userFTP: 250,
            userWeight: 70
        )
        
        // Decode FIT file back via official FITSwiftSDK Decoder + FitListener
        let stream = FITSwiftSDK.InputStream(data: data)
        let decoder = FITSwiftSDK.Decoder(stream: stream)
        #expect(try decoder.isFIT() == true)
        #expect(try decoder.checkIntegrity() == true)
        
        let listener = FitListener()
        decoder.addMesgListener(listener)
        try decoder.read()
        let messages = listener.fitMessages
        
        // 1. HRV messages: 2 for i=10 (5+1) + 1 for i=20 (only 0.72 valid) = 3 HrvMesgs
        #expect(messages.hrvMesgs.count == 3)
        let firstHrv = messages.hrvMesgs[0]
        #expect(abs((firstHrv.getTime(index: 0) ?? 0) - 0.62) < 0.005)
        let thirdHrv = messages.hrvMesgs[2]
        #expect(abs((thirdHrv.getTime(index: 0) ?? 0) - 0.72) < 0.005)
        
        // 2. Lap 1 (>= 30 samples) includes NP, totalWork, and totalCalories
        #expect(messages.lapMesgs.count == 2)
        let decodedLap1 = messages.lapMesgs[0]
        #expect(decodedLap1.getNormalizedPower() == 250)
        #expect((decodedLap1.getTotalWork() ?? 0) >= 9_500)
        #expect((decodedLap1.getTotalCalories() ?? 0) >= 9)
        
        // 3. Session includes NP, IF, TSS, Work, Calories, and active lap timer sum (60s)
        #expect(messages.sessionMesgs.count == 1)
        let session = messages.sessionMesgs[0]
        #expect(session.getNormalizedPower() == 250)
        #expect(abs((session.getIntensityFactor() ?? 0) - 1.0) < 0.02)
        #expect((session.getTrainingStressScore() ?? 0) > 1.0)
        #expect((session.getTotalWork() ?? 0) >= 14_500)
        #expect((session.getTotalCalories() ?? 0) >= 14)
        #expect(abs((session.getTotalTimerTime() ?? 0) - 60.0) < 0.5)
    }
    
    // MARK: - SessionRecoveryStore & Periodic Autosave
    
    @Test func recoveryStorePersistsLoadsAndExportsInterruptedDualSession() async throws {
        let tempDir = try makeTempExportDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let exportDir = tempDir.appendingPathComponent("exports", isDirectory: true)
        try FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)
        
        let store = SessionRecoveryStore(directory: tempDir)
        let start = Date(timeIntervalSince1970: 1_710_792_000)
        let ptsA = (0..<15).map { Trackpoint(time: start.addingTimeInterval(Double($0)), hr: 145, power: 230, cadence: 90) }
        let ptsB = (0..<15).map { Trackpoint(time: start.addingTimeInterval(Double($0)), hr: 144, power: 226, cadence: 89) }
        var lap = Lap(index: 0, startTime: start, type: .work)
        lap.activeDuration = 15
        
        let snapshot = SessionRecoverySnapshot(
            workoutName: "Interrupted Tempo",
            startTime: start,
            laps: [lap],
            trackpointsA: ptsA,
            trackpointsB: ptsB,
            powerMeterNameA: "Stages",
            powerMeterNameB: "Assioma",
            userFTP: 250,
            userWeight: 72
        )
        
        try await store.save(snapshot)
        let loaded = await store.load()
        #expect(loaded != nil)
        #expect(loaded?.workoutName == "Interrupted Tempo")
        #expect(loaded?.totalTrackpoints == 15)
        #expect(loaded?.durationSeconds == 15)
        
        let exported = try await store.exportRecoveredFiles(from: snapshot, outputDirectory: exportDir)
        // Set A (.tcx + .fit) + Set B (.tcx + .fit) = 4 files
        #expect(exported.count == 4)
        #expect(exported.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
        
        // Checkpoint cleared automatically after successful recovery export
        let afterExport = await store.load()
        #expect(afterExport == nil)
    }
    
    @Test func sessionManagerAutosavesPeriodicallyAndRecoversOnNextLaunch() async throws {
        let tempDir = try makeTempExportDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let exportDir = tempDir.appendingPathComponent("exports", isDirectory: true)
        try FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)
        
        let clock = TestClock()
        let settings = MockSettingsProvider()
        let timer = SessionTimer(autoStartSystemTimer: false, now: clock.now)
        let store = SessionRecoveryStore(directory: tempDir)
        let manager = WorkoutSessionManager(
            settings: settings,
            locationProvider: MockLocationProvider(),
            sessionTimer: timer,
            recorderA: SessionRecorder(settings: settings, exportDirectory: exportDir, now: clock.now),
            recorderB: SessionRecorder(settings: settings, exportDirectory: exportDir, now: clock.now),
            errorManager: ErrorManager(),
            now: clock.now,
            recoveryStore: store,
            autosaveIntervalTicks: 5
        )
        
        let trainer = MockTrainer(name: "Test Trainer")
        trainer.cyclingPower = 240
        trainer.heartRate = 148
        manager.recorderA.powerSource = PowerSensor(peripheral: trainer)
        manager.recorderA.hrSource = HeartRateSensor(peripheral: trainer)
        
        manager.startWorkout(recA: manager.recorderA, recB: manager.recorderB, control: nil)
        manager.startRecording()
        
        // Advance 5 ticks -> triggers autosave checkpoint
        for _ in 0..<5 {
            clock.advance(by: 1.0)
            timer.advanceOneSecond()
        }
        await manager.waitForPendingAutosave()
        
        // Simulate app relaunch with a fresh manager sharing the same recovery store
        let relaunchedManager = WorkoutSessionManager(
            settings: settings,
            locationProvider: MockLocationProvider(),
            sessionTimer: SessionTimer(autoStartSystemTimer: false, now: clock.now),
            recorderA: SessionRecorder(settings: settings, exportDirectory: exportDir, now: clock.now),
            recorderB: SessionRecorder(settings: settings, exportDirectory: exportDir, now: clock.now),
            errorManager: ErrorManager(),
            now: clock.now,
            recoveryStore: store
        )
        await relaunchedManager.checkForPendingRecovery()
        #expect(relaunchedManager.pendingRecoverySnapshot != nil)
        #expect(relaunchedManager.pendingRecoverySnapshot?.trackpointsA.count == 5)
        
        await relaunchedManager.recoverPendingSession(outputDirectory: exportDir)
        #expect(relaunchedManager.pendingRecoverySnapshot == nil)
        #expect(relaunchedManager.exportedFiles.count == 2)
    }
}
