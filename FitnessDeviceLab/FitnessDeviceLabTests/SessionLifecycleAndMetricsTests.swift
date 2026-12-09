import Testing
import Foundation
@testable import FitnessDeviceLab

@MainActor
struct SessionLifecycleAndMetricsTests {
    
    private func makeSUT() -> (WorkoutSessionManager, SessionTimer, MockSettingsProvider, ErrorManager, URL) {
        let clock = TestClock()
        let settings = MockSettingsProvider()
        settings.userFTP = 250
        settings.userWeight = 75
        settings.userLTHR = 170
        let location = MockLocationProvider()
        let timer = SessionTimer(autoStartSystemTimer: false, now: clock.now)
        let error = ErrorManager()
        let exportDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SessionLifecycleTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)
        let recorderA = SessionRecorder(settings: settings, exportDirectory: exportDir, now: clock.now)
        let recorderB = SessionRecorder(settings: settings, exportDirectory: exportDir, now: clock.now)
        let manager = WorkoutSessionManager(
            settings: settings,
            locationProvider: location,
            sessionTimer: timer,
            recorderA: recorderA,
            recorderB: recorderB,
            errorManager: error,
            now: clock.now
        )
        return (manager, timer, settings, error, exportDir)
    }
    
    // MARK: - Pre-Recording & Pause Aggregate Isolation
    
    @Test func testPreRecordingAndPausedTicksDoNotCorruptAggregates() {
        let (sut, timer, _, _, exportDir) = makeSUT()
        defer { try? FileManager.default.removeItem(at: exportDir) }
        let trainer = MockTrainer()
        trainer.capabilities = [.cyclingPower, .heartRate, .fitnessMachine]
        trainer.cyclingPower = 400
        trainer.heartRate = 180
        
        sut.recorderA.powerSource = PowerSensor(peripheral: trainer)
        sut.recorderA.hrSource = HeartRateSensor(peripheral: trainer)
        
        sut.startWorkout(recA: sut.recorderA, recB: sut.recorderB, control: nil)
        
        // 5 ticks BEFORE recording starts (at 400W / 180bpm)
        for _ in 0..<5 { timer.advanceOneSecond() }
        
        // Live metrics should update, but session aggregates must remain untouched
        #expect(sut.recorderA.engine.liveStandard.instant == 400)
        #expect(sut.recorderA.engine.calculatedMetrics.standard.avgPower == nil)
        #expect(sut.recorderA.engine.calculatedMetrics.speed.distance == nil)
        #expect(sut.recorderA.trackpoints.isEmpty)
        
        // Record 4 seconds at 200W / 140bpm
        trainer.cyclingPower = 200
        trainer.heartRate = 140
        sut.startRecording()
        for _ in 0..<4 { timer.advanceOneSecond() }
        
        #expect(sut.recorderA.trackpoints.count == 4)
        #expect(sut.recorderA.engine.calculatedMetrics.standard.avgPower == 200)
        #expect(sut.recorderA.engine.calculatedMetrics.hr.avg == 140)
        // First trackpoint should already have a computed speed (no 1-second lag)
        #expect((sut.recorderA.trackpoints.first?.speed ?? 0) > 0)
        
        // Pause and drop power/HR to 0W / 80bpm for 5 ticks
        sut.pauseWorkout()
        trainer.cyclingPower = 0
        trainer.heartRate = 80
        for _ in 0..<5 { timer.advanceOneSecond() }
        
        // Session & lap averages must NOT be dragged down by paused ticks
        #expect(sut.recorderA.trackpoints.count == 4)
        #expect(sut.recorderA.engine.calculatedMetrics.standard.avgPower == 200)
        #expect(sut.recorderA.engine.calculatedMetrics.hr.avg == 140)
        #expect(sut.recorderA.engine.currentLapMetrics.standard.avgPower == 200)
    }
    
    // MARK: - Lap Alignment Across Pauses
    
    @Test func testLapTimestampsRemainAlignedWithNominalTimeAfterPause() {
        let (sut, timer, _, _, exportDir) = makeSUT()
        defer { try? FileManager.default.removeItem(at: exportDir) }
        let trainer = MockTrainer()
        trainer.cyclingPower = 220
        sut.recorderA.powerSource = PowerSensor(peripheral: trainer)
        
        sut.startWorkout(recA: sut.recorderA, recB: sut.recorderB, control: nil)
        sut.startRecording()
        
        // Simulate a 10-minute pause by moving sessionStartTime into the past relative to wall clock
        sut.sessionStartTime = Date().addingTimeInterval(-600)
        for _ in 0..<3 { timer.advanceOneSecond() }
        
        // Trigger a manual lap after the simulated pause
        sut.manualLap()
        trainer.cyclingPower = 300
        for _ in 0..<3 { timer.advanceOneSecond() }
        
        let lap2 = sut.laps.last
        let lastPoint = sut.recorderA.trackpoints.last
        #expect(lap2 != nil)
        #expect(lastPoint != nil)
        if let lap2, let lastPoint {
            // Lap 2 startTime must be <= subsequent nominal trackpoints (not 600s ahead!)
            #expect(lap2.startTime <= lastPoint.time)
        }
        #expect(sut.recorderA.engine.currentLapMetrics.standard.avgPower == 300)
        #expect((sut.recorderA.engine.currentLapMetrics.speed.distance ?? 0) > 0)
        #expect(sut.recorderA.engine.currentLapDuration > 0)
    }
    
    // MARK: - Cancel Session & Consecutive Workout Reset
    
    @Test func testCancelSessionStopsTimer() {
        let (sut, timer, _, _, exportDir) = makeSUT()
        defer { try? FileManager.default.removeItem(at: exportDir) }
        sut.startWorkout(recA: sut.recorderA, recB: sut.recorderB, control: nil)
        #expect(timer.isActive == true)
        #expect(sut.isLoaded == true)
        
        sut.cancelSession()
        #expect(timer.isActive == false)
        #expect(sut.isLoaded == false)
        #expect(sut.isRecording == false)
    }
    
    @Test func testStartWorkoutResetsStaleStateFromPreviousSession() {
        let (sut, timer, _, _, exportDir) = makeSUT()
        defer { try? FileManager.default.removeItem(at: exportDir) }
        sut.selectedWorkout = StructuredWorkout(name: "W1", description: "", steps: [
            WorkoutStep(duration: 60, targetPowerPercent: 0.8)
        ])
        sut.startWorkout(recA: sut.recorderA, recB: sut.recorderB, control: nil)
        sut.workoutDifficultyScale = 1.25
        sut.startRecording()
        timer.advanceOneSecond()
        #expect(sut.sessionStartTime != nil)
        
        sut.stopWorkout()
        
        // Start a second session
        sut.startWorkout(recA: sut.recorderA, recB: sut.recorderB, control: nil)
        #expect(sut.sessionStartTime == nil)
        #expect(sut.workoutDifficultyScale == 1.0)
        #expect(sut.currentTargetPower == nil)
        #expect(sut.currentTargetHR == nil)
    }
    
    // MARK: - Pause Stops HR-ERG Windup & Lookahead Clamping
    
    @Test func testHRControlDoesNotWindUpWhilePaused() {
        let (sut, timer, _, _, exportDir) = makeSUT()
        defer { try? FileManager.default.removeItem(at: exportDir) }
        let trainer = MockTrainer()
        trainer.capabilities = [.heartRate, .cyclingPower, .fitnessMachine]
        trainer.heartRate = 135
        let controllable = ControllableTrainer(peripheral: trainer)
        sut.recorderA.hrSource = HeartRateSensor(peripheral: trainer)
        
        sut.selectedWorkout = StructuredWorkout(name: "HR", description: "", steps: [
            WorkoutStep(duration: 300, targetHeartRatePercent: 0.85)
        ])
        sut.ergModeEnabled = true
        sut.startWorkout(recA: sut.recorderA, recB: sut.recorderB, control: controllable)
        sut.startRecording()
        timer.advanceOneSecond()
        
        let wattsBeforePause = trainer.lastSetTargetPower
        #expect(wattsBeforePause != nil)
        
        sut.pauseWorkout()
        trainer.heartRate = 70 // HR drops sharply while paused
        for _ in 0..<10 { timer.advanceOneSecond() }
        
        #expect(trainer.lastSetTargetPower == wattsBeforePause)
    }
    
    @Test func testLookaheadBlendFactorDoesNotOvershootWhenTimeRemainingNegative() {
        let calculator = TrainerSetpointCalculator()
        let current = WorkoutStep(duration: 60, targetPowerPercent: 1.0) // 200W
        let next = WorkoutStep(duration: 60, targetPowerPercent: 0.5)    // 100W
        
        // timeInStep = 65 -> timeRemaining = -5 (past end of step)
        let input = TrainerSetpointCalculator.Input(
            currentStep: current,
            nextStep: next,
            timeInStep: 65,
            isFinished: false,
            ftp: 200,
            lthr: 170,
            difficultyScale: 1.0,
            currentHR: nil
        )
        let watts = calculator.calculate(input: input)
        #expect(watts == 100) // Clamped to nextStartPower, no overshoot below 100W
    }
    
    // MARK: - Dual HRM RR Intervals
    
    @Test func testDualHRMSensorsDrainIndependentlyWithoutCrossContamination() {
        let (sut, timer, _, _, exportDir) = makeSUT()
        defer { try? FileManager.default.removeItem(at: exportDir) }
        let hrmA = MockTrainer()
        hrmA.capabilities = [.heartRate]
        hrmA.heartRate = 140
        hrmA.latestRRIntervals = [0.42, 0.43]
        
        let hrmB = MockTrainer()
        hrmB.capabilities = [.heartRate]
        hrmB.heartRate = 142
        hrmB.latestRRIntervals = [0.51, 0.52]
        
        sut.recorderA.hrSource = HeartRateSensor(peripheral: hrmA)
        sut.recorderB.hrSource = HeartRateSensor(peripheral: hrmB)
        
        sut.startWorkout(recA: sut.recorderA, recB: sut.recorderB, control: nil)
        sut.startRecording()
        timer.advanceOneSecond()
        
        #expect(hrmA.latestRRIntervals.isEmpty)
        #expect(hrmB.latestRRIntervals.isEmpty)
        #expect(sut.recorderA.trackpoints.first?.rrIntervals == [0.42, 0.43])
        #expect(sut.recorderB.trackpoints.first?.rrIntervals == [0.51, 0.52])
    }
    
    // MARK: - DataFieldEngine & DataFieldViews
    
    @Test func testDataFieldEnginePopulatesSpeedSeaLevelAndLapMetricsAndResetsCleanly() {
        let settings = MockSettingsProvider()
        settings.userFTP = 250
        settings.userWeight = 75
        settings.ftpAltitude = 0
        let engine = DataFieldEngine(settings: settings)
        let start = Date()
        
        for i in 0..<5 {
            let pt = Trackpoint(
                time: start.addingTimeInterval(Double(i)),
                hr: 140 + i,
                power: 200 + i * 10,
                cadence: 90,
                altitude: 1000,
                speed: 10.0 + Double(i) * 0.5
            )
            engine.updateMetrics(from: [], latestPoint: pt, lapStartTime: start, lapDuration: Double(i + 1), isRecording: true)
        }
        
        #expect(engine.calculatedMetrics.speed.avg != nil)
        #expect(engine.calculatedMetrics.speed.max == 12.0)
        #expect(engine.calculatedMetrics.seaLevel.maxPower != nil)
        #expect(engine.calculatedMetrics.home.maxPower != nil)
        #expect(engine.currentLapMetrics.seaLevel.avgPower != nil)
        #expect(DataFieldType.lapTime.value(for: engine, settings: settings) == 5.0)
        
        // Verify lapSlWkg uses userWeight (not FTP)
        if let slAvg = engine.currentLapMetrics.seaLevel.avgPower,
           let slWkg = DataFieldType.lapSlWkg.value(for: engine, settings: settings) {
            #expect(abs(slWkg - (slAvg / 75.0)) < 0.001)
        } else {
            Issue.record("Expected non-nil lapSlWkg")
        }
        
        engine.reset()
        #expect(engine.liveStandard.instant == nil)
        #expect(engine.currentSpeed == nil)
        #expect(engine.currentLapDuration == 0)
    }
    
    // MARK: - HRV Artifact Filter
    
    @Test func testHRVArtifactCorrectionRejectsEdgeAndMidOutliersAndHonorsThreshold() {
        let start = Date()
        var beats: [Beat] = []
        // 100 steady beats at 0.60s (100 bpm) with extreme artifacts at index 0, 50, and 99
        for i in 0..<100 {
            let rr: Double
            if i == 0 || i == 50 || i == 99 {
                rr = 1.40 // Ectopic spike inside 0.3..2.0s physiological bounds
            } else {
                rr = 0.60 + (i % 2 == 0 ? 0.003 : -0.003)
            }
            beats.append(Beat(time: start.addingTimeInterval(Double(i)), rr: rr))
        }
        
        let metrics = HRVEngine.calculateMetrics(beats: beats, config: .hrvLoggerExercise)
        #expect(metrics.avnn != nil)
        if let avnn = metrics.avnn {
            // If all 3 spikes were rejected, AVNN is ~600ms (with spikes it would be ~624ms)
            #expect(abs(avnn - 600.0) < 2.0, "Expected ~600ms after rejecting edge and mid outliers, got \(avnn)")
        }
    }
    
    // MARK: - Export, Filenames & Discard Cleanup
    
    @Test func testFileNameGeneratorSanitizesColonsAndSupportsSetLabel() {
        let start = Date(timeIntervalSince1970: 1710792000)
        let metaA = ExportMetadata(workoutName: "VO2 Max: 4x4m", powerMeterName: "KICKR/1", hrmName: "HRM:Pro", setLabel: "SetA")
        let metaB = ExportMetadata(workoutName: "VO2 Max: 4x4m", powerMeterName: "KICKR/1", hrmName: "HRM:Pro", setLabel: "SetB")
        
        let nameA = FileNameGenerator.generate(metadata: metaA, startTime: start, extension: "fit")
        let nameB = FileNameGenerator.generate(metadata: metaB, startTime: start, extension: "fit")
        
        #expect(!nameA.contains(":"))
        #expect(!nameA.contains("/"))
        #expect(nameA != nameB)
        #expect(nameA.contains("SetA"))
        #expect(nameB.contains("SetB"))
    }
    
    @Test func testTCXExportIncludesRequiredSchemaFieldsAndLapsWithoutInvalidValueTag() throws {
        let start = Date()
        let trackpoints = (0..<20).map { i in
            Trackpoint(
                time: start.addingTimeInterval(Double(i)),
                hr: 145,
                power: 220,
                cadence: 90,
                speed: 9.5,
                powerBalance: 51.0
            )
        }
        var lap1 = Lap(index: 0, startTime: start, type: .warmup)
        lap1.endTime = start.addingTimeInterval(10)
        lap1.activeDuration = 10
        var lap2 = Lap(index: 1, startTime: start.addingTimeInterval(10), type: .work)
        lap2.endTime = start.addingTimeInterval(20)
        lap2.activeDuration = 10
        
        let tempDir = try makeTempExportDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        
        let exporter = TCXExporter()
        let url = try exporter.encode(
            metadata: ExportMetadata(workoutName: "Schema: Test"),
            trackpoints: trackpoints,
            userWeight: 75,
            laps: [lap1, lap2],
            outputDirectory: tempDir
        )
        
        let xml = try String(contentsOf: url, encoding: .utf8)
        #expect(!xml.contains("<ns3:Value>"))
        #expect(xml.contains("<Calories>0</Calories>"))
        #expect(xml.contains("<Intensity>Active</Intensity>"))
        #expect(xml.contains("<TriggerMethod>Manual</TriggerMethod>"))
        let lapCount = xml.components(separatedBy: "<Lap StartTime=").count - 1
        #expect(lapCount == 2)
    }
    
    @Test func testDualRecorderStopExportsRecorderBEvenWhenRecorderAFails() async throws {
        let (sut, timer, _, _, exportDir) = makeSUT()
        defer { try? FileManager.default.removeItem(at: exportDir) }
        
        // Recorder A has a sensor assigned but produces NO data (nil HR/power/cadence)
        let brokenSensor = MockTrainer()
        brokenSensor.capabilities = [.heartRate]
        brokenSensor.heartRate = nil
        sut.recorderA.hrSource = HeartRateSensor(peripheral: brokenSensor)
        
        // Recorder B has a working power sensor
        let workingSensor = MockTrainer()
        workingSensor.capabilities = [.cyclingPower]
        workingSensor.cyclingPower = 240
        sut.recorderB.powerSource = PowerSensor(peripheral: workingSensor)
        
        sut.startWorkout(recA: sut.recorderA, recB: sut.recorderB, control: nil)
        sut.startRecording()
        for _ in 0..<5 { timer.advanceOneSecond() }
        
        sut.stopWorkout()
        await sut.waitForPendingSave()
        
        #expect(!sut.exportedFiles.isEmpty)
        #expect(sut.exportedFiles.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
    }
    
    @Test func testDiscardSessionDeletesFilesAndClearsChartPoints() throws {
        let (sut, _, settings, errorManager, exportDir) = makeSUT()
        defer { try? FileManager.default.removeItem(at: exportDir) }
        let bluetooth = BluetoothManager(settings: settings, errorManager: errorManager, driver: MockBluetoothDriver())
        let vm = WorkoutPlayerViewModel(workoutManager: sut, bluetoothManager: bluetooth, settings: settings)
        
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("discard_test_\(UUID().uuidString).tcx")
        try "test".write(to: tempURL, atomically: true, encoding: .utf8)
        #expect(FileManager.default.fileExists(atPath: tempURL.path))
        
        sut.exportedFiles = [tempURL]
        vm.chartPointsA = [Trackpoint(time: Date(), power: 200)]
        vm.recorderA.trackpoints = [Trackpoint(time: Date(), power: 200)]
        
        vm.discardSession()
        
        #expect(sut.exportedFiles.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: tempURL.path))
        #expect(vm.chartPointsA.isEmpty)
        #expect(vm.recorderA.trackpoints.isEmpty)
    }
}
