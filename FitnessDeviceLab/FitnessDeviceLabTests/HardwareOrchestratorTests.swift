import Testing
import Foundation
@testable import FitnessDeviceLab

@MainActor
struct HardwareOrchestratorTests {
    
    @Test func testStructuredWorkoutPowerStep() async throws {
        let trainer = MockTrainer()
        let controllable = ControllableTrainer(peripheral: trainer)!
        let controller = TrainerController(trainer: controllable)
        let calculator = TrainerSetpointCalculator()
        let settings = MockSettingsProvider()
        settings.userFTP = 200.0
        
        let orchestrator = HardwareOrchestrator(
            trainerController: controller,
            setpointCalculator: calculator,
            settings: settings
        )
        
        let step = WorkoutStep(duration: 60, targetPowerPercent: 0.5) // 100W
        
        let result = orchestrator.update(
            selectedWorkout: nil as StructuredWorkout?,
            freeRideMode: .resistance,
            manualTargetPower: 150,
            manualTargetHR: 140,
            resistanceLevel: 25.0,
            ergModeEnabled: true,
            workoutStep: step,
            nextStep: nil as WorkoutStep?,
            timeInStep: 10,
            isFinished: false,
            difficultyScale: 1.0,
            currentHR: nil as Int?
        )
        
        #expect(result.power == 100)
        #expect(trainer.lastSetTargetPower == 100)
    }
    
    @Test func testFreeRideResistanceMode() async throws {
        let trainer = MockTrainer()
        let controllable = ControllableTrainer(peripheral: trainer)!
        let controller = TrainerController(trainer: controllable)
        let calculator = TrainerSetpointCalculator()
        let settings = MockSettingsProvider()
        
        let orchestrator = HardwareOrchestrator(
            trainerController: controller,
            setpointCalculator: calculator,
            settings: settings
        )
        
        let result = orchestrator.update(
            selectedWorkout: nil as StructuredWorkout?,
            freeRideMode: .resistance,
            manualTargetPower: 150,
            manualTargetHR: 140,
            resistanceLevel: 30.0,
            ergModeEnabled: false,
            workoutStep: nil as WorkoutStep?,
            nextStep: nil as WorkoutStep?,
            timeInStep: 0,
            isFinished: false,
            difficultyScale: 1.0,
            currentHR: nil as Int?
        )
        
        #expect(result.power == nil)
        #expect(trainer.lastSetResistanceLevel == 30.0)
    }

    @Test func testFreeRidePowerMode() async throws {
        let trainer = MockTrainer()
        let controllable = ControllableTrainer(peripheral: trainer)!
        let controller = TrainerController(trainer: controllable)
        let calculator = TrainerSetpointCalculator()
        let settings = MockSettingsProvider()
        
        let orchestrator = HardwareOrchestrator(
            trainerController: controller,
            setpointCalculator: calculator,
            settings: settings
        )
        
        let result = orchestrator.update(
            selectedWorkout: nil as StructuredWorkout?,
            freeRideMode: .power,
            manualTargetPower: 220,
            manualTargetHR: 140,
            resistanceLevel: 30.0,
            ergModeEnabled: false,
            workoutStep: nil as WorkoutStep?,
            nextStep: nil as WorkoutStep?,
            timeInStep: 0,
            isFinished: false,
            difficultyScale: 1.0,
            currentHR: nil as Int?
        )
        
        #expect(result.power == 220)
        #expect(trainer.lastSetTargetPower == 220)
    }
    
    @Test func testHRErgBypassesPowerMatchAndResetsOnModeExit() {
        let clock = TestClock()
        let trainer = MockTrainer()
        let controllable = ControllableTrainer(peripheral: trainer)!
        let controller = TrainerController(trainer: controllable)
        let calculator = TrainerSetpointCalculator(now: clock.now)
        let settings = MockSettingsProvider()
        settings.userFTP = 250.0
        settings.userLTHR = 170
        settings.powerMatchEnabled = true
        
        let orchestrator = HardwareOrchestrator(
            trainerController: controller,
            setpointCalculator: calculator,
            settings: settings
        )
        
        // Structured HR step should bypass PowerMatch so dual closed loops don't fight
        let hrStep = WorkoutStep(duration: 300, targetHeartRatePercent: 0.85)
        let hrResult = orchestrator.update(
            selectedWorkout: nil,
            freeRideMode: .resistance,
            manualTargetPower: 150,
            manualTargetHR: 140,
            resistanceLevel: 40,
            ergModeEnabled: true,
            workoutStep: hrStep,
            nextStep: nil,
            timeInStep: 5,
            isFinished: false,
            difficultyScale: 1.0,
            currentHR: 140,
            externalPowerWatts: 100,
            currentCadenceRPM: 90,
            isExternalMeterDistinctFromTrainer: true
        )
        #expect(orchestrator.isPowerMatchActive == false)
        #expect(trainer.lastSetTargetPower == hrResult.power)
        
        // Switching to Resistance resets HR control state
        clock.advance(by: 1.0)
        _ = orchestrator.update(
            selectedWorkout: nil,
            freeRideMode: .resistance,
            manualTargetPower: 150,
            manualTargetHR: 140,
            resistanceLevel: 40,
            ergModeEnabled: false,
            workoutStep: hrStep,
            nextStep: nil,
            timeInStep: 6,
            isFinished: false,
            difficultyScale: 1.0,
            currentHR: 140
        )
        #expect(orchestrator.hrControlStatus == .inactive)
        
        // Entering Free Ride HR ERG seeds cleanly from livePowerWatts (e.g. 210W) instead of dropping to 50% FTP
        clock.advance(by: 1.0)
        let freeHR = orchestrator.update(
            selectedWorkout: nil,
            freeRideMode: .heartRate,
            manualTargetPower: 150,
            manualTargetHR: 145,
            resistanceLevel: 40,
            ergModeEnabled: false,
            workoutStep: nil,
            nextStep: nil,
            timeInStep: 0,
            isFinished: false,
            difficultyScale: 1.0,
            currentHR: 145,
            isPedaling: true,
            isStandby: false,
            livePowerWatts: 210
        )
        #expect(freeHR.power == 210)
        #expect(orchestrator.hrControlStatus == .active)
        #expect(orchestrator.isPowerMatchActive == false)
    }
}
