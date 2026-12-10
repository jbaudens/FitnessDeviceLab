import Testing
import Foundation
@testable import FitnessDeviceLab

@Suite("Coaching Controls & Altitude ERG")
@MainActor
struct CoachingControlsTests {
    
    private func makeSession(
        altitude: Double? = nil,
        scaleErgToAltitude: Bool = false
    ) -> (WorkoutSessionManager, SessionTimer, MockSettingsProvider, MockTrainer) {
        let clock = TestClock()
        let settings = MockSettingsProvider()
        settings.userFTP = 250
        settings.ftpAltitude = 0
        settings.scaleErgToAltitude = scaleErgToAltitude
        
        let location = MockLocationProvider()
        location.currentAltitude = altitude
        
        let timer = SessionTimer(autoStartSystemTimer: false, now: clock.now)
        let manager = WorkoutSessionManager(
            settings: settings,
            locationProvider: location,
            sessionTimer: timer,
            recorderA: SessionRecorder(settings: settings, now: clock.now),
            recorderB: SessionRecorder(settings: settings, now: clock.now),
            errorManager: ErrorManager(),
            now: clock.now
        )
        let trainer = MockTrainer(name: "Smart Trainer")
        return (manager, timer, settings, trainer)
    }
    
    // MARK: - Altitude-Adjusted ERG Scaling
    
    @Test func altitudeErgScalingAdjustsTargetPowerOnlyWhenEnabled() {
        // 1. Disabled -> 100% FTP step at 2000m still commands 250W
        let (managerOff, timerOff, _, trainerOff) = makeSession(altitude: 2000, scaleErgToAltitude: false)
        managerOff.selectedWorkout = StructuredWorkout(
            name: "Threshold",
            description: "",
            steps: [WorkoutStep(duration: 300, targetPowerPercent: 1.0, type: .work, targetCadence: 90)]
        )
        managerOff.ergModeEnabled = true
        managerOff.startWorkout(recA: managerOff.recorderA, recB: managerOff.recorderB, control: ControllableTrainer(peripheral: trainerOff))
        managerOff.startRecording()
        timerOff.advanceOneSecond()
        
        #expect(managerOff.isAltitudeErgScalingActive == false)
        #expect(trainerOff.lastSetTargetPower == 250)
        
        // 2. Enabled -> 100% FTP step at 2000m scales down to localFTP (~229W)
        let (managerOn, timerOn, _, trainerOn) = makeSession(altitude: 2000, scaleErgToAltitude: true)
        managerOn.selectedWorkout = StructuredWorkout(
            name: "Threshold",
            description: "",
            steps: [WorkoutStep(duration: 300, targetPowerPercent: 1.0, type: .work, targetCadence: 90)]
        )
        managerOn.ergModeEnabled = true
        managerOn.startWorkout(recA: managerOn.recorderA, recB: managerOn.recorderB, control: ControllableTrainer(peripheral: trainerOn))
        managerOn.startRecording()
        timerOn.advanceOneSecond()
        
        let expectedLocalFTP = Int(round(250.0 * DataFieldEngine.getAltitudeRatio(meters: 2000)))
        #expect(managerOn.isAltitudeErgScalingActive == true)
        #expect(trainerOn.lastSetTargetPower == expectedLocalFTP)
        #expect((trainerOn.lastSetTargetPower ?? 250) < 240)
    }
    
    // MARK: - In-Ride Step Skip, Previous/Restart, and +1m Extend
    
    @Test func stepNavigationSupportsSkipRestartPreviousAndExtend() {
        let (manager, timer, _, _) = makeSession()
        let workout = StructuredWorkout(
            name: "Intervals",
            description: "",
            steps: [
                WorkoutStep(duration: 300, targetPowerPercent: 0.5, type: .warmup),
                WorkoutStep(duration: 180, targetPowerPercent: 0.95, type: .work, targetCadence: 92),
                WorkoutStep(duration: 120, targetPowerPercent: 0.45, type: .cooldown)
            ]
        )
        manager.selectedWorkout = workout
        manager.startWorkout(recA: manager.recorderA, recB: manager.recorderB, control: nil)
        manager.startRecording()
        
        #expect(manager.currentStepIndex == 0)
        #expect(manager.canSkipStep == true)
        #expect(manager.laps.count == 1)
        
        // Skip warmup -> immediately lands at step 1 and opens a new lap
        manager.skipCurrentStep()
        #expect(manager.currentStepIndex == 1)
        #expect(manager.timeInStep == 0)
        #expect(manager.laps.count == 2)
        
        // Advance 10 seconds into step 1, then hit previous -> restarts step 1 (since > 5s in)
        for _ in 0..<10 { timer.advanceOneSecond() }
        #expect(manager.timeInStep == 10)
        manager.previousOrRestartStep()
        #expect(manager.currentStepIndex == 1)
        #expect(manager.timeInStep == 0)
        
        // Hit previous again immediately (<= 5s in) -> goes back to step 0
        manager.previousOrRestartStep()
        #expect(manager.currentStepIndex == 0)
        #expect(manager.timeInStep == 0)
        
        // Extend step 0 by +60s -> duration grows from 300s to 360s
        manager.extendCurrentStep(by: 60)
        #expect(manager.selectedWorkout?.steps[0].duration == 360)
        
        // Skip to final step -> canSkipStep becomes false
        manager.skipCurrentStep()
        manager.skipCurrentStep()
        #expect(manager.currentStepIndex == 2)
        #expect(manager.canSkipStep == false)
    }
    
    // MARK: - Settings Persistence
    
    @Test func scaleErgToAltitudePersistsAndResetsToDefault() {
        let (defaults, suiteName) = makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        
        let settings = SettingsManager(defaults: defaults, secretStore: InMemorySecretStore())
        #expect(settings.scaleErgToAltitude == false)
        
        settings.setScaleErgToAltitude(true)
        let reloaded = SettingsManager(defaults: defaults, secretStore: InMemorySecretStore())
        #expect(reloaded.scaleErgToAltitude == true)
        
        let vm = SettingsViewModel(settings: reloaded)
        vm.resetToDefaults()
        #expect(reloaded.scaleErgToAltitude == false)
    }
}
