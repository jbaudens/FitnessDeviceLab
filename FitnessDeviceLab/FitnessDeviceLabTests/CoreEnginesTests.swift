import Testing
import Foundation
@testable import FitnessDeviceLab

// MARK: - PowerMath

@Suite("PowerMath")
struct PowerMathTests {
    
    @Test func rolling30sAveragesHandlesEmptyShortAndSlidingWindows() {
        #expect(PowerMath.generate30sRollingAverages(from: []).isEmpty)
        
        let short = [100.0, 200.0, 300.0]
        let shortRolling = PowerMath.generate30sRollingAverages(from: short)
        #expect(shortRolling == [100.0, 150.0, 200.0])
        
        // 30 samples of 100W followed by 1 sample of 400W -> window average becomes (29*100 + 400)/30 = 110W
        let samples = Array(repeating: 100.0, count: 30) + [400.0]
        let rolling = PowerMath.generate30sRollingAverages(from: samples)
        #expect(rolling.count == 31)
        #expect(abs(rolling[29] - 100.0) < 0.0001)
        #expect(abs(rolling[30] - 110.0) < 0.0001)
    }
    
    @Test func normalizedPowerMatchesSteadyAndExceedsAverageForVariablePower() {
        #expect(PowerMath.calculateNP(fromSamples: []) == nil)
        #expect(PowerMath.calculateNP(from30sRollingAverages: []) == nil)
        
        let steady = Array(repeating: 250.0, count: 60)
        let steadyNP = PowerMath.calculateNP(fromSamples: steady)
        #expect(steadyNP != nil)
        if let steadyNP {
            #expect(abs(steadyNP - 250.0) < 0.001)
        }
        
        // Alternating 60s @ 100W and 60s @ 300W repeated (avg = 200W; 4th-power NP exceeds average)
        let block = Array(repeating: 100.0, count: 60) + Array(repeating: 300.0, count: 60)
        let variable = block + block
        let variableNP = PowerMath.calculateNP(fromSamples: variable)
        #expect(variableNP != nil)
        if let variableNP {
            #expect(variableNP > 200.0)
            #expect(variableNP < 300.0)
        }
    }
    
    @Test func intensityFactorAndTSSCalculationAndZeroFTPGuard() {
        #expect(PowerMath.calculateIF(np: 250, ftp: 0) == 0)
        #expect(PowerMath.calculateIF(np: 250, ftp: -10) == 0)
        #expect(abs(PowerMath.calculateIF(np: 250, ftp: 250) - 1.0) < 0.0001)
        #expect(abs(PowerMath.calculateIF(np: 200, ftp: 250) - 0.8) < 0.0001)
        
        // 1 hour (3600s) at FTP (IF = 1.0) = exactly 100 TSS
        let tss = PowerMath.calculateTSS(durationSeconds: 3600, np: 250, ifValue: 1.0, ftp: 250)
        #expect(abs(tss - 100.0) < 0.0001)
        #expect(PowerMath.calculateTSS(durationSeconds: 3600, np: 250, ifValue: 1.0, ftp: 0) == 0)
    }
}

// MARK: - TrainerController

@Suite("TrainerController")
@MainActor
struct TrainerControllerTests {
    
    @Test func deduplicatesIdenticalCommandsAndResetsOppositeModeCache() {
        let trainer = MockTrainer()
        let controllable = ControllableTrainer(peripheral: trainer)!
        let controller = TrainerController(trainer: controllable)
        
        // Duplicate power commands should send only once
        controller.setTargetPower(200)
        controller.setTargetPower(200)
        controller.setTargetPower(220)
        #expect(trainer.receivedTargetPowers == [200, 220])
        
        // Switching to resistance sends command and clears power cache
        controller.setResistanceLevel(40.0)
        controller.setResistanceLevel(40.0)
        #expect(trainer.receivedResistanceLevels == [40.0])
        
        // Returning to previous power (220W) must re-send because resistance mode cleared power cache
        controller.setTargetPower(220)
        #expect(trainer.receivedTargetPowers == [200, 220, 220])
        
        // Returning to previous resistance (40%) must re-send because power mode was active
        controller.setResistanceLevel(40.0)
        #expect(trainer.receivedResistanceLevels == [40.0, 40.0])
    }
    
    @Test func resetAndTrainerSwapClearCachedCommands() {
        let trainer1 = MockTrainer(name: "Trainer 1")
        let trainer2 = MockTrainer(name: "Trainer 2")
        let controller = TrainerController(trainer: ControllableTrainer(peripheral: trainer1))
        
        controller.setTargetPower(180)
        controller.reset()
        controller.setTargetPower(180)
        #expect(trainer1.receivedTargetPowers == [180, 180])
        
        // Swapping trainer clears cache so identical wattage is sent to the new trainer
        controller.trainer = ControllableTrainer(peripheral: trainer2)
        controller.setTargetPower(180)
        #expect(trainer2.receivedTargetPowers == [180])
        
        // Nil trainer is a safe no-op
        controller.trainer = nil
        controller.setTargetPower(250)
        controller.setResistanceLevel(50)
        #expect(trainer2.receivedTargetPowers == [180])
    }
}

// MARK: - LapManager

@Suite("LapManager")
@MainActor
struct LapManagerTests {
    
    @Test func lapLifecycleTicksAndCloseIdempotency() {
        let manager = LapManager()
        let t0 = Date(timeIntervalSince1970: 1_000)
        
        // Empty guards
        manager.recordTick(delta: 1.0)
        manager.closeCurrentLap(at: t0)
        #expect(manager.laps.isEmpty)
        #expect(manager.lapCount == 0)
        #expect(manager.currentLap == nil)
        
        // Lap 0
        manager.startNewLap(type: .warmup, at: t0)
        manager.recordTick(delta: 5.0)
        manager.recordTick(delta: 0.0)   // ignored
        manager.recordTick(delta: -2.0)  // ignored
        #expect(manager.lapCount == 1)
        #expect(manager.currentLap?.index == 0)
        #expect(manager.currentLap?.duration == 5.0)
        #expect(manager.currentLap?.endTime == nil)
        
        // Lap 1 closes Lap 0
        let t1 = t0.addingTimeInterval(5.0)
        manager.startNewLap(type: .work, at: t1)
        #expect(manager.lapCount == 2)
        #expect(manager.laps[0].endTime == t1)
        #expect(manager.laps[1].index == 1)
        #expect(manager.laps[1].type == .work)
        
        // Close Lap 1 idempotently
        let t2 = t0.addingTimeInterval(15.0)
        manager.closeCurrentLap(at: t2)
        manager.closeCurrentLap(at: t0.addingTimeInterval(99.0))
        #expect(manager.laps[1].endTime == t2)
        
        manager.reset()
        #expect(manager.laps.isEmpty)
    }
}

// MARK: - ComputationActor

@Suite("ComputationActor")
@MainActor
struct ComputationActorTests {
    
    @Test func computesSessionLapAndHRVMetrics() async {
        let actor = ComputationActor()
        let start = Date(timeIntervalSince1970: 1_710_792_000)
        let settings = MetricsSettings(userFTP: 250, userWeight: 75, ftpAltitude: 0)
        
        // 120s of data: first 60s @ 200W, next 60s @ 300W, steady 0.8s RR intervals
        let trackpoints: [Trackpoint] = (0..<120).map { i in
            Trackpoint(
                time: start.addingTimeInterval(Double(i)),
                hr: 140,
                power: i < 60 ? 200 : 300,
                cadence: 90,
                altitude: 0,
                speed: 10.0,
                rrIntervals: [0.80]
            )
        }
        let lapStart = start.addingTimeInterval(60)
        
        let result = await actor.calculateMetrics(
            trackpoints: trackpoints,
            relevantPoints: trackpoints,
            lapStartTime: lapStart,
            metricsSettings: settings
        )
        
        #expect(result != nil)
        if let result {
            #expect((result.sessionComplex.standard.normalizedPower ?? 0) > 250)
            #expect((result.sessionComplex.standard.tss ?? 0) > 0)
            #expect(abs((result.lapComplex.standard.avgPower ?? 0) - 300.0) < 0.01)
            #expect(abs((result.lapComplex.standard.normalizedPower ?? 0) - 300.0) < 1.0)
            #expect(result.hrv.avnn != nil)
            #expect(abs((result.hrv.avnn ?? 0) - 800.0) < 1.0)
        }
        
        let lapOnly = await actor.calculateLapMetrics(points: Array(trackpoints.suffix(60)), metricsSettings: settings)
        #expect(abs((lapOnly.standard.avgPower ?? 0) - 300.0) < 0.01)
    }
    
    @Test func returnsNilOrEmptyWhenTaskCancelled() async {
        let actor = ComputationActor()
        let start = Date(timeIntervalSince1970: 1_710_792_000)
        let settings = MetricsSettings(userFTP: 250, userWeight: 75, ftpAltitude: 0)
        let points = (0..<40).map { Trackpoint(time: start.addingTimeInterval(Double($0)), power: 200) }
        
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            let metrics = await actor.calculateMetrics(
                trackpoints: points,
                relevantPoints: points,
                lapStartTime: start,
                metricsSettings: settings
            )
            let lap = await actor.calculateLapMetrics(points: points, metricsSettings: settings)
            return (metrics, lap)
        }
        
        let (metrics, lap) = await task.value
        #expect(metrics == nil)
        #expect(lap.standard.avgPower == nil)
    }
}

// MARK: - Workout Models & WorkoutPhysicsEngine

@Suite("WorkoutModelsAndPhysics")
struct WorkoutModelAndPhysicsTests {
    
    @Test(arguments: [
        (0.40, WorkoutZone.z1),
        (0.55, WorkoutZone.z1),
        (0.56, WorkoutZone.z2),
        (0.75, WorkoutZone.z2),
        (0.90, WorkoutZone.z3),
        (1.05, WorkoutZone.z4),
        (1.20, WorkoutZone.z5),
        (1.50, WorkoutZone.z6),
        (1.51, WorkoutZone.z7)
    ])
    func powerZoneThresholds(intensity: Double, expected: WorkoutZone) {
        #expect(WorkoutZone.forIntensity(intensity) == expected)
    }
    
    @Test(arguments: [
        (0.70, WorkoutZone.z1),
        (0.82, WorkoutZone.z1),
        (0.89, WorkoutZone.z2),
        (0.94, WorkoutZone.z3),
        (1.00, WorkoutZone.z4),
        (1.03, WorkoutZone.z5),
        (1.06, WorkoutZone.z6),
        (1.07, WorkoutZone.z7)
    ])
    func hrZoneThresholds(hrPercent: Double, expected: WorkoutZone) {
        #expect(WorkoutZone.forHRIntensity(hrPercent) == expected)
    }
    
    @Test func zoneRangesAreContiguousAndBounded() {
        let powerRanges = WorkoutZone.allCases.map { $0.powerRange(ftp: 200) }
        #expect(powerRanges.first?.min == 0)
        #expect(powerRanges.last?.max == nil)
        for i in 0..<(powerRanges.count - 1) {
            #expect(powerRanges[i].max != nil)
            #expect((powerRanges[i].max ?? 0) + 1 == powerRanges[i + 1].min)
        }
        
        let hrRanges = WorkoutZone.allCases.map { $0.hrRange(lthr: 170) }
        #expect(hrRanges.first?.min == 0)
        #expect(hrRanges.last?.max == nil)
        for i in 0..<(hrRanges.count - 1) {
            #expect((hrRanges[i].max ?? 0) + 1 == hrRanges[i + 1].min)
        }
    }
    
    @Test func workoutStepRampClampingAndMetricsClassification() {
        let ramp = WorkoutStep(duration: 100, targetPowerPercent: 0.5, endTargetPowerPercent: 1.0, type: .warmup)
        #expect(ramp.isRamp == true)
        #expect(ramp.powerAt(time: -10) == 0.5)
        #expect(ramp.powerAt(time: 50) == 0.75)
        #expect(ramp.powerAt(time: 150) == 1.0)
        #expect(ramp.currentZone == .z2) // avg 0.75 -> Z2
        
        let zeroDuration = WorkoutStep(duration: 0, targetPowerPercent: 0.8, endTargetPowerPercent: 1.0)
        #expect(zeroDuration.powerAt(time: 10) == 0.8)
        
        let hrOnly = WorkoutStep(duration: 60, targetHeartRatePercent: 0.96, type: .work)
        #expect(hrOnly.isRamp == false)
        #expect(hrOnly.powerAt(time: 30) == nil)
        #expect(hrOnly.currentZone == .z4)
        
        let hybrid = StructuredWorkout(name: "Hybrid", description: "", steps: [ramp, hrOnly, hrOnly])
        #expect(hybrid.hasPower == true)
        #expect(hybrid.hasHR == true)
        #expect(hybrid.isHybrid == true)
        #expect(hybrid.primaryMetric == .heartRate)
    }
    
    @Test func workoutPhysicsCalculatesAverageIntensityIFTSSAndPrimaryZone() {
        let emptySteps: [WorkoutStep] = []
        #expect(WorkoutPhysicsEngine.calculateAverageIntensity(for: emptySteps) == 0)
        #expect(WorkoutPhysicsEngine.calculateIntensityFactor(for: emptySteps) == 0)
        #expect(WorkoutPhysicsEngine.calculateTSS(for: emptySteps) == 0)
        
        // 1 hour steady at 1.0 FTP -> IF = 1.0, TSS = 100, Zone = Z4
        let thresholdSteps = [WorkoutStep(duration: 3600, targetPowerPercent: 1.0, type: .work)]
        #expect(abs(WorkoutPhysicsEngine.calculateAverageIntensity(for: thresholdSteps) - 1.0) < 0.0001)
        #expect(abs(WorkoutPhysicsEngine.calculateIntensityFactor(for: thresholdSteps) - 1.0) < 0.001)
        #expect(abs(WorkoutPhysicsEngine.calculateTSS(for: thresholdSteps) - 100.0) < 0.1)
        #expect(WorkoutPhysicsEngine.determinePrimaryZone(for: thresholdSteps) == .z4)
        
        // Ramp 0.5 -> 1.0 over 100s has average intensity 0.75
        let rampSteps = [WorkoutStep(duration: 100, targetPowerPercent: 0.5, endTargetPowerPercent: 1.0, type: .warmup)]
        #expect(abs(WorkoutPhysicsEngine.calculateAverageIntensity(for: rampSteps) - 0.75) < 0.0001)
        // No .work steps -> falls back to all steps -> 0.75 -> Z2
        #expect(WorkoutPhysicsEngine.determinePrimaryZone(for: rampSteps) == .z2)
        
        // Work steps dominate primaryZone over warmup/cooldown
        let mixed = [
            WorkoutStep(duration: 600, targetPowerPercent: 0.5, type: .warmup),
            WorkoutStep(duration: 300, targetPowerPercent: 1.15, type: .work),
            WorkoutStep(duration: 600, targetPowerPercent: 0.45, type: .cooldown)
        ]
        #expect(WorkoutPhysicsEngine.determinePrimaryZone(for: mixed) == .z5)
        
        // HR-only work steps classify using HR thresholds
        let hrWork = [WorkoutStep(duration: 300, targetHeartRatePercent: 0.85, type: .work)]
        #expect(WorkoutPhysicsEngine.determinePrimaryZone(for: hrWork) == .z2)
    }
}

// MARK: - DataFieldEngine & DataFieldType

@Suite("DataFieldEngineAndTypes")
@MainActor
struct DataFieldEngineAndTypeTests {
    
    @Test func altitudeRatioFormulaAndBounds() {
        #expect(abs(DataFieldEngine.getAltitudeRatio(meters: 0) - 1.0) < 0.0001)
        #expect(abs(DataFieldEngine.getAltitudeRatio(meters: -500) - 1.0) < 0.0001)
        
        let ratio2000m = DataFieldEngine.getAltitudeRatio(meters: 2000)
        // 1 - 0.0112 * 4 - 0.0190 * 2 = 1 - 0.0448 - 0.038 = 0.9172
        #expect(abs(ratio2000m - 0.9172) < 0.0001)
        
        // Extreme altitude floors at 0.5
        #expect(DataFieldEngine.getAltitudeRatio(meters: 10_000) == 0.5)
    }
    
    @Test func staticCalculateProducesComplexMetricsAcrossAltitudes() {
        let start = Date(timeIntervalSince1970: 1_710_792_000)
        let settings = MetricsSettings(userFTP: 250, userWeight: 75, ftpAltitude: 1000)
        
        // 60 seconds @ 250W at 2000m altitude
        let trackpoints = (0..<60).map { i in
            Trackpoint(
                time: start.addingTimeInterval(Double(i)),
                hr: 150,
                power: 250,
                cadence: 90,
                altitude: 2000,
                speed: 10.0
            )
        }
        
        let (metrics, live) = DataFieldEngine.calculate(from: trackpoints, settings: settings, includeComplex: true)
        
        #expect(metrics.standard.avgPower == 250)
        #expect(metrics.standard.normalizedPower != nil)
        #expect(metrics.standard.intensityFactor != nil)
        #expect(metrics.standard.tss != nil)
        
        // Sea-level equivalent power at 2000m must be higher than raw power
        #expect((metrics.seaLevel.avgPower ?? 0) > 250)
        #expect((metrics.seaLevel.normalizedPower ?? 0) > (metrics.standard.normalizedPower ?? 0))
        // Home (1000m) sits between 2000m local and 0m sea level
        #expect((metrics.home.avgPower ?? 0) > 250)
        #expect((metrics.home.avgPower ?? 0) < (metrics.seaLevel.avgPower ?? 0))
        
        // Rolling averages populated
        #expect(live.standard.power3s == 250)
        #expect(live.standard.power10s == 250)
        #expect(live.standard.power30s == 250)
        #expect((live.seaLevel.power3s ?? 0) > 250)
    }
    
    @Test func engineThrottlesAndCompletesAsyncComplexMetricsDeterministically() async {
        let clock = TestClock()
        let settings = MockSettingsProvider()
        settings.userFTP = 250
        settings.userWeight = 75
        let engine = DataFieldEngine(settings: settings, now: clock.now)
        
        var points: [Trackpoint] = []
        let start = clock.current
        for i in 0..<35 {
            clock.advance(by: 1.0)
            let pt = Trackpoint(
                time: start.addingTimeInterval(Double(i)),
                hr: 145,
                power: 250,
                cadence: 90,
                altitude: 0,
                speed: 10.0
            )
            points.append(pt)
            engine.updateMetrics(from: points, latestPoint: pt, lapStartTime: start, lapDuration: Double(i + 1), isRecording: true)
        }
        
        await engine.waitForComplexMetrics()
        
        #expect(engine.liveStandard.power3s == 250)
        #expect(engine.liveStandard.power10s == 250)
        #expect(engine.liveStandard.power30s == 250)
        #expect(engine.calculatedMetrics.standard.normalizedPower != nil)
        #expect(abs((engine.calculatedMetrics.standard.normalizedPower ?? 0) - 250.0) < 1.0)
        #expect(engine.currentLapMetrics.standard.normalizedPower != nil)
    }
    
    @Test func dataFieldFormattingAndUnitsCoverAllCategories() {
        #expect(DataFieldType.speed.format(10.0) == "36.0")
        #expect(DataFieldType.distance.format(2500.0) == "2.50")
        #expect(DataFieldType.lapTime.format(125.0) == "2:05")
        #expect(DataFieldType.intensityFactor.format(0.875) == "0.88")
        #expect(DataFieldType.tss.format(42.34) == "42.3")
        #expect(DataFieldType.currentPower.format(249.6) == "250")
        #expect(DataFieldType.dfaAlpha1.format(0.752) == "0.75")
        
        #expect(DataFieldType.currentHR.isHR == true)
        #expect(DataFieldType.lapAvgHR.isHR == true)
        #expect(DataFieldType.currentPower.isHR == false)
        #expect(DataFieldType.dfaAlpha1.isHR == false)
        
        // Smoke-check all cases have valid formatting and do not crash on value lookup
        let settings = MockSettingsProvider()
        let engine = DataFieldEngine(settings: settings)
        for field in DataFieldType.allCases {
            let formatted = field.format(123.45)
            #expect(!formatted.isEmpty)
            _ = field.value(for: engine, settings: settings)
            _ = field.unit
            _ = field.color
        }
    }
}
