import Testing
import Foundation
@testable import FitnessDeviceLab

@MainActor
struct TrainerSetpointCalculatorTests {

    @Test func testConstantPowerStep() async throws {
        let calculator = TrainerSetpointCalculator()
        let step = WorkoutStep(duration: 60, targetPowerPercent: 0.5) // 50% FTP
        let input = TrainerSetpointCalculator.Input(
            currentStep: step,
            nextStep: nil,
            timeInStep: 10,
            isFinished: false,
            ftp: 200,
            lthr: 170,
            difficultyScale: 1.0,
            currentHR: nil
        )
        
        let setpoint = calculator.calculate(input: input)
        #expect(setpoint == 100) // 50% of 200
    }
    
    @Test func testDifficultyScaling() async throws {
        let calculator = TrainerSetpointCalculator()
        let step = WorkoutStep(duration: 60, targetPowerPercent: 0.5) // 50% FTP
        let input = TrainerSetpointCalculator.Input(
            currentStep: step,
            nextStep: nil,
            timeInStep: 10,
            isFinished: false,
            ftp: 200,
            lthr: 170,
            difficultyScale: 1.1, // +10%
            currentHR: nil
        )
        
        let setpoint = calculator.calculate(input: input)
        #expect(setpoint == 110) // 55% of 200
    }
    
    @Test func testRampPowerStep() async throws {
        let calculator = TrainerSetpointCalculator()
        // Ramp from 50% to 100% over 100s
        let step = WorkoutStep(duration: 100, targetPowerPercent: 0.5, endTargetPowerPercent: 1.0)
        
        // At 50s, should be 75% FTP
        let input = TrainerSetpointCalculator.Input(
            currentStep: step,
            nextStep: nil,
            timeInStep: 50,
            isFinished: false,
            ftp: 200,
            lthr: 170,
            difficultyScale: 1.0,
            currentHR: nil
        )
        
        let setpoint = calculator.calculate(input: input)
        #expect(setpoint == 150) // 75% of 200
    }
    
    @Test func testHRControlInitialBaseWithoutHRMUsesSafeFallback() async throws {
        let calculator = TrainerSetpointCalculator()
        let step = WorkoutStep(duration: 60, targetHeartRatePercent: 0.8) // 80% LTHR
        let input = TrainerSetpointCalculator.Input(
            currentStep: step,
            nextStep: nil,
            timeInStep: 0,
            isFinished: false,
            ftp: 200,
            lthr: 170,
            difficultyScale: 1.0,
            currentHR: nil
        )
        
        let setpoint = calculator.calculate(input: input)
        // Conservative 50% FTP baseline when no HR sensor is providing telemetry
        #expect(setpoint == 100)
        #expect(calculator.hrControlStatus == .sensorLost(seconds: 1))
    }
    
    @Test func testHRControlAdjustmentNoTickOneDerivativeKickAndSmoothRamp() {
        let clock = TestClock()
        let calculator = TrainerSetpointCalculator(now: clock.now)
        let step = WorkoutStep(duration: 60, targetHeartRatePercent: 0.8) // 80% LTHR = 136 BPM
        let expectedBase = calculator.expectedPowerForHR(hrPercent: 0.8, ftp: 200) // ~106.7W

        // Tick 1: HR is 36 bpm below target (100 vs 136). With zero tick-1 derivative kick,
        // adjustment must be bounded by the per-second slew limit (max(3, 200*0.03) = 6W/s), never a +40W jolt!
        let input1 = TrainerSetpointCalculator.Input(
            currentStep: step,
            nextStep: nil,
            timeInStep: 0,
            isFinished: false,
            ftp: 200,
            lthr: 170,
            difficultyScale: 1.0,
            currentHR: 100
        )
        let setpoint1 = calculator.calculate(input: input1) ?? 0
        #expect(calculator.hrControlStatus == .active)
        #expect(Double(setpoint1) > expectedBase)
        #expect(Double(setpoint1) - expectedBase <= 6.5)

        // Subsequent ticks while HR stays below target ramp smoothly upward
        var previous = setpoint1
        for t in 1...5 {
            clock.advance(by: 1.0)
            let input = TrainerSetpointCalculator.Input(
                currentStep: step,
                nextStep: nil,
                timeInStep: Double(t),
                isFinished: false,
                ftp: 200,
                lthr: 170,
                difficultyScale: 1.0,
                currentHR: 100
            )
            let next = calculator.calculate(input: input) ?? 0
            #expect(next >= previous)
            #expect(next - previous <= 7)
            previous = next
        }
        #expect(previous > setpoint1)
    }
    
    @Test func testHRControlDeadbandPreventsMicroChatter() {
        let clock = TestClock()
        let calculator = TrainerSetpointCalculator(now: clock.now)
        let step = WorkoutStep(duration: 300, targetHeartRatePercent: 0.85) // 144.5 bpm
        
        let first = calculator.calculate(input: TrainerSetpointCalculator.Input(
            currentStep: step, nextStep: nil, timeInStep: 0, isFinished: false,
            ftp: 250, lthr: 170, difficultyScale: 1.0, currentHR: 145
        ))
        
        // Alternating 144 / 145 / 146 stays inside ±1.5 bpm deadband -> zero wattage chatter
        for t in 1...6 {
            clock.advance(by: 1.0)
            let jitterHR = t.isMultiple(of: 2) ? 144 : 145
            let watts = calculator.calculate(input: TrainerSetpointCalculator.Input(
                currentStep: step, nextStep: nil, timeInStep: Double(t), isFinished: false,
                ftp: 250, lthr: 170, difficultyScale: 1.0, currentHR: jitterHR
            ))
            #expect(watts == first)
        }
    }
    
    @Test func testHRControlFreezesInStandbyAndWhileCoasting() {
        let clock = TestClock()
        let calculator = TrainerSetpointCalculator(now: clock.now)
        
        // Standby freeze: low HR must NOT wind up wattage while waiting to record
        let standby1 = calculator.calculateManualHR(
            targetHR: 150, currentHR: 80, ftp: 250, lthr: 170,
            seedWatts: 150, isPedaling: true, isStandby: true
        )
        #expect(calculator.hrControlStatus == .standby)
        for _ in 0..<10 {
            clock.advance(by: 1.0)
            let standbyNext = calculator.calculateManualHR(
                targetHR: 150, currentHR: 80, ftp: 250, lthr: 170,
                seedWatts: 150, isPedaling: true, isStandby: true
            )
            #expect(standbyNext == standby1)
        }
        
        // Active recording starts ramping smoothly
        clock.advance(by: 1.0)
        let activeWatts = calculator.calculateManualHR(
            targetHR: 150, currentHR: 120, ftp: 250, lthr: 170,
            seedWatts: 150, isPedaling: true, isStandby: false
        )
        #expect(calculator.hrControlStatus == .active)
        #expect((activeWatts ?? 0) > (standby1 ?? 0))
        
        // Coasting freeze: stops pedaling, HR drops sharply -> wattage stays frozen
        for _ in 0..<10 {
            clock.advance(by: 1.0)
            let coastWatts = calculator.calculateManualHR(
                targetHR: 150, currentHR: 85, ftp: 250, lthr: 170,
                seedWatts: nil, isPedaling: false, isStandby: false
            )
            #expect(calculator.hrControlStatus == .coasting)
            #expect(coastWatts == activeWatts)
        }
    }
    
    @Test func testHRControlSensorDropoutHoldsBrieflyThenEasesDown() {
        let clock = TestClock()
        let calculator = TrainerSetpointCalculator(now: clock.now)
        
        // Establish high working power (220W) with valid HR
        let active = calculator.calculateManualHR(
            targetHR: 165, currentHR: 160, ftp: 250, lthr: 170,
            seedWatts: 220, isPedaling: true, isStandby: false
        ) ?? 0
        #expect(active >= 220)
        
        // Drop HR for 10 seconds -> should hold watts steady without crashing the interval
        for _ in 0..<10 {
            clock.advance(by: 1.0)
            let held = calculator.calculateManualHR(
                targetHR: 165, currentHR: nil, ftp: 250, lthr: 170,
                isPedaling: true, isStandby: false
            ) ?? 0
            #expect(held == active)
        }
        
        // Continue dropout past 15s -> should ease down safely toward 50% FTP (125W)
        var latest = active
        for _ in 0..<30 {
            clock.advance(by: 1.0)
            latest = calculator.calculateManualHR(
                targetHR: 165, currentHR: nil, ftp: 250, lthr: 170,
                isPedaling: true, isStandby: false
            ) ?? 0
        }
        #expect(latest < active)
        #expect(latest == 125)
    }
    
    @Test func testHRControlLookaheadTransitionDoesNotSnapBackwards() {
        let clock = TestClock()
        let calculator = TrainerSetpointCalculator(now: clock.now)
        let step1 = WorkoutStep(duration: 60, targetHeartRatePercent: 0.75)
        let step2 = WorkoutStep(duration: 60, targetHeartRatePercent: 0.97)
        
        // Steady in step 1 (~127.5 bpm)
        let baseStep1 = calculator.calculate(input: TrainerSetpointCalculator.Input(
            currentStep: step1, nextStep: step2, timeInStep: 10, isFinished: false,
            ftp: 200, lthr: 170, difficultyScale: 1.0, currentHR: 127
        )) ?? 0
        
        // 0.5s before transition: lookahead blends upward toward step 2 (~190W)
        clock.advance(by: 1.0)
        let blended = calculator.calculate(input: TrainerSetpointCalculator.Input(
            currentStep: step1, nextStep: step2, timeInStep: 59.5, isFinished: false,
            ftp: 200, lthr: 170, difficultyScale: 1.0, currentHR: 127
        )) ?? 0
        #expect(blended > baseStep1)
        
        // Step 2 begins: wattage must carry over from the blended power, never snapping back to baseStep1
        clock.advance(by: 1.0)
        let step2Start = calculator.calculate(input: TrainerSetpointCalculator.Input(
            currentStep: step2, nextStep: nil, timeInStep: 0.5, isFinished: false,
            ftp: 200, lthr: 170, difficultyScale: 1.0, currentHR: 127
        )) ?? 0
        #expect(step2Start >= blended)
    }
    
    @Test func testExpectedPowerCurveIsSmoothAndLowFTPFloorScales() {
        let calculator = TrainerSetpointCalculator()
        
        // No zone-boundary cliff between 82% and 83% LTHR (previously jumped +30W at 200W FTP)
        let p82 = calculator.expectedPowerForHR(hrPercent: 0.82, ftp: 200)
        let p83 = calculator.expectedPowerForHR(hrPercent: 0.83, ftp: 200)
        #expect(p83 > p82)
        #expect(p83 - p82 < 10.0)
        
        // Low-FTP rider (80W FTP) with HR far above target should be allowed below 50W (down to 25W floor)
        let clock = TestClock()
        let lowFTPCalc = TrainerSetpointCalculator(now: clock.now)
        var watts = 60
        for _ in 0..<25 {
            clock.advance(by: 1.0)
            watts = lowFTPCalc.calculateManualHR(
                targetHR: 120, currentHR: 165, ftp: 80, lthr: 160,
                seedWatts: 55, isPedaling: true, isStandby: false
            ) ?? 60
        }
        #expect(watts < 50)
        #expect(watts >= 25)
    }
    
    @Test func testLookaheadAnticipation() async throws {
        let calculator = TrainerSetpointCalculator()
        let currentStep = WorkoutStep(duration: 60, targetPowerPercent: 0.5) // 100W
        let nextStep = WorkoutStep(duration: 60, targetPowerPercent: 1.0) // 200W
        
        // At 59s (within 2s lookahead window): midpoint between 100W and 200W = 150W
        let input = TrainerSetpointCalculator.Input(
            currentStep: currentStep,
            nextStep: nextStep,
            timeInStep: 59,
            isFinished: false,
            ftp: 200,
            lthr: 170,
            difficultyScale: 1.0,
            currentHR: nil
        )
        
        let setpoint = calculator.calculate(input: input)
        #expect(setpoint == 150)
    }
    
    @Test func testLookaheadHRZoneCorrelation() async throws {
        let calculator = TrainerSetpointCalculator()
        let currentStep = WorkoutStep(duration: 60, targetPowerPercent: 0.5) // 100W
        
        // Next step is 97% LTHR (midpoint of 94%->90% FTP and 100%->100% FTP = 95% FTP = 190W)
        let nextStep = WorkoutStep(duration: 60, targetHeartRatePercent: 0.97)
        
        // At 59s: blendFactor = 0.5 -> midpoint between 100W and 190W = 145W
        let input = TrainerSetpointCalculator.Input(
            currentStep: currentStep,
            nextStep: nextStep,
            timeInStep: 59,
            isFinished: false,
            ftp: 200,
            lthr: 170,
            difficultyScale: 1.0,
            currentHR: nil
        )
        
        let setpoint = calculator.calculate(input: input)
        #expect(setpoint == 145)
    }
}
