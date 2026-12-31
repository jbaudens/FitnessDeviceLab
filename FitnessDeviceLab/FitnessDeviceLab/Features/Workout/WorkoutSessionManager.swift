import Foundation
import Combine
import Observation

@Observable
public class WorkoutSessionManager {
    // MARK: - Recorders (Injected from outside)
    public var recorderA: SessionRecorder
    public var recorderB: SessionRecorder
    
    // MARK: - Controller Components
    public let trainerController = TrainerController()
    private let setpointCalculator: TrainerSetpointCalculator
    private let sessionTimer: SessionTimer
    private let stateMachine = WorkoutStateMachine()
    private let hardwareOrchestrator: HardwareOrchestrator
    private let now: () -> Date
    private var saveTask: Task<Void, Never>?
    private let recoveryStore: SessionRecoveryStore?
    private let autosaveIntervalTicks: Int
    private var recordedTicksSinceAutosave: Int = 0
    private var autosaveTask: Task<Void, Never>?
    
    public var pendingRecoverySnapshot: SessionRecoverySnapshot?
    
    // MARK: - Workout State
    public var freeRideControlMode: FreeRideControlMode = .resistance

    public var manualTargetPower: Int = 100
    public var manualTargetHR: Int = 130
    
    public var isRecording = false
    public var isLoaded = false
    public var isPaused = false
    public var isSaving = false
    
    public var sessionStartTime: Date?
    public var workoutElapsedTime: TimeInterval { sessionTimer.elapsedTime }
    /// Offset applied when skipping, rewinding, or restarting structured workout steps.
    public var workoutTimeOffset: TimeInterval = 0
    /// Effective position along the structured workout timeline (accounts for step jumps).
    public var effectiveWorkoutTime: TimeInterval {
        max(0, workoutElapsedTime + workoutTimeOffset)
    }
    private var lastRecordedElapsedTime: TimeInterval = 0
    
    public var activeProfile: ActivityProfile = .defaultProfile
    public var selectedWorkout: StructuredWorkout?
    public var ergModeEnabled = false
    public var resistanceLevel: Double = 40.0
    public var workoutDifficultyScale: Double = 1.0
    
    public var currentStepIndex: Int = 0
    public var timeInStep: TimeInterval = 0
    public var currentTargetPower: Int? = nil
    public var currentTargetHR: Int? = nil
    private var lastCountdownSecond: Int? = nil
    
    let lapManager = LapManager()
    public var laps: [Lap] { lapManager.laps }
    
    public var exportedFiles: [URL] = []
    
    @ObservationIgnored
    public var activeRecorders: [SessionRecorder] {
        [recorderA, recorderB].filter { $0.hasAnySensor }
    }
    
    public let settings: SettingsProvider
    private let locationProvider: LocationProvider
    private let errorManager: ErrorManager
    
    public init(settings: SettingsProvider, 
                locationProvider: LocationProvider, 
                sessionTimer: SessionTimer,
                recorderA: SessionRecorder,
                recorderB: SessionRecorder,
                errorManager: ErrorManager,
                now: @escaping () -> Date = Date.init,
                recoveryStore: SessionRecoveryStore? = nil,
                autosaveIntervalTicks: Int = 15) {
        self.settings = settings
        self.locationProvider = locationProvider
        self.sessionTimer = sessionTimer
        self.recorderA = recorderA
        self.recorderB = recorderB
        self.errorManager = errorManager
        self.now = now
        self.recoveryStore = recoveryStore
        self.autosaveIntervalTicks = max(1, autosaveIntervalTicks)
        self.setpointCalculator = TrainerSetpointCalculator(now: now)
        
        self.hardwareOrchestrator = HardwareOrchestrator(
            trainerController: trainerController,
            setpointCalculator: setpointCalculator,
            settings: settings
        )
        
        // Default manual targets to user-specific values (clamped safely to physiological bounds)
        self.manualTargetPower = Int(settings.userFTP * 0.6)
        self.manualTargetHR = clampedTargetHR(settings.userLTHR - 20)
        
        setupTimerCallback()
    }
    
    private func setupTimerCallback() {
        sessionTimer.onTick = { [weak self] in
            self?.tick()
        }
    }
    
    /// Starts the workout orchestration with the provided recorders and control source.
    public func startWorkout(recA: SessionRecorder, recB: SessionRecorder, control: ControllableTrainer?) {
        // We use the passed recorders (usually the ones owned by the manager or VM)
        self.recorderA = recA
        self.recorderB = recB
        self.trainerController.trainer = control
        
        setpointCalculator.reset()
        hardwareOrchestrator.resetPowerMatch()
        trainerController.reset()
        lapManager.reset()
        stateMachine.reset()
        
        sessionTimer.reset()
        sessionStartTime = nil
        workoutTimeOffset = 0
        lastRecordedElapsedTime = 0
        currentStepIndex = 0
        timeInStep = 0
        currentTargetPower = nil
        currentTargetHR = nil
        lastCountdownSecond = nil
        workoutDifficultyScale = 1.0
        isPaused = false
        isRecording = false
        isSaving = false
        exportedFiles = []
        recordedTicksSinceAutosave = 0
        
        // Set default manual targets if no workout is selected
        if selectedWorkout == nil {
            manualTargetPower = Int(settings.userFTP * 0.6)
            manualTargetHR = clampedTargetHR(settings.userLTHR - 20)
        }
        
        recorderA.prepare()
        recorderB.prepare()
        
        isLoaded = true
        
        // Start the timer
        sessionTimer.start()
    }
    
    /// Cancels a loaded session before recording begins and stops the session timer.
    public func cancelSession() {
        isLoaded = false
        isRecording = false
        isPaused = false
        sessionStartTime = nil
        workoutTimeOffset = 0
        lastRecordedElapsedTime = 0
        currentStepIndex = 0
        timeInStep = 0
        currentTargetPower = nil
        currentTargetHR = nil
        
        recorderA.isRecording = false
        recorderB.isRecording = false
        
        setpointCalculator.reset()
        hardwareOrchestrator.resetPowerMatch()
        trainerController.reset()
        lapManager.reset()
        stateMachine.reset()
        sessionTimer.reset()
        recordedTicksSinceAutosave = 0
        clearRecoveryCheckpoint()
    }
    
    public func startRecording() {
        guard isLoaded, !isRecording else { return }
        
        let start = now()
        sessionStartTime = start
        lastRecordedElapsedTime = workoutElapsedTime
        
        let initialStepType = selectedWorkout?.steps.first?.type ?? .work
        lapManager.startNewLap(type: initialStepType, at: start)
        
        isRecording = true
        isPaused = false
        sessionTimer.resume()
        
        recorderA.isRecording = true
        recorderB.isRecording = true
    }
    
    public func pauseWorkout() {
        guard isRecording else { return }
        isPaused = true
        recorderA.isRecording = false
        recorderB.isRecording = false
        recorderA.resetSpeed()
        recorderB.resetSpeed()
        setpointCalculator.resetTiming()
        sessionTimer.pause()
    }
    
    public func resumeWorkout() {
        guard isRecording else { return }
        isPaused = false
        setpointCalculator.resetTiming()
        recorderA.isRecording = true
        recorderB.isRecording = true
        sessionTimer.resume()
    }
    
    public func manualLap() {
        guard isRecording, !isPaused else { return }
        let currentStepType = currentWorkoutStep?.type ?? .work
        lapManager.startNewLap(type: currentStepType, at: currentNominalTime())
        WorkoutFeedback.lap(audioEnabled: settings.audioCuesEnabled)
    }
    
    private func currentNominalTime(fallback fallbackNow: Date? = nil) -> Date {
        guard let start = sessionStartTime else { return fallbackNow ?? now() }
        return start.addingTimeInterval(workoutElapsedTime)
    }
    
    public func increaseDifficulty() {
        if selectedWorkout != nil {
            workoutDifficultyScale = min(2.0, workoutDifficultyScale + 0.01)
        } else {
            // Manual adjustment for Free Ride
            adjustManualTarget(amount: 5)
        }
    }
    
    public func decreaseDifficulty() {
        if selectedWorkout != nil {
            workoutDifficultyScale = max(0.5, workoutDifficultyScale - 0.01)
        } else {
            // Manual adjustment for Free Ride (backward compatibility with existing buttons)
            adjustManualTarget(amount: -5)
        }
    }
    
    public func adjustManualTarget(amount: Int) {
        if selectedWorkout != nil {
            if ergModeEnabled {
                // Adjust difficulty scale (amount is in percent points)
                let delta = Double(amount) / 100.0
                let newScale = min(2.0, max(0.5, workoutDifficultyScale + delta))
                // Round to 2 decimal places to avoid floating point drift
                workoutDifficultyScale = round(newScale * 100.0) / 100.0
            } else {
                // Adjust resistance level
                resistanceLevel = min(100.0, max(0.0, resistanceLevel + Double(amount)))
            }
        } else {
            switch freeRideControlMode {
            case .resistance:
                resistanceLevel = min(100.0, max(0.0, resistanceLevel + Double(amount)))
            case .power:
                manualTargetPower = max(0, manualTargetPower + amount)
            case .heartRate:
                manualTargetHR = clampedTargetHR(manualTargetHR + amount)
            }
        }
    }
    
    private func clampedTargetHR(_ bpm: Int) -> Int {
        let upperBound = max(40, settings.maxHR)
        return min(upperBound, max(40, bpm))
    }
    
    public var canEnableErgMode: Bool {
        return trainerController.trainer?.supportsPowerControl ?? false
    }
    
    /// Current closed-loop PowerMatch offset (watts) applied to the trainer.
    public var powerMatchOffsetWatts: Int { hardwareOrchestrator.powerMatchOffsetWatts }
    
    /// True when PowerMatch is actively controlling the trainer using a distinct Set A external power meter.
    public var isPowerMatchActive: Bool { hardwareOrchestrator.isPowerMatchActive }
    
    /// Current state of the HR ERG control loop (active, standby, coasting, or HRM dropout).
    public var hrControlStatus: TrainerSetpointCalculator.HRControlStatus { hardwareOrchestrator.hrControlStatus }
    
    /// Current altitude from location provider or manual settings override.
    public var currentEffectiveAltitude: Double? {
        locationProvider.currentAltitude ?? settings.altitudeOverride
    }
    
    /// Effective FTP currently applied to structured ERG targets.
    public var effectiveErgFTP: Double {
        hardwareOrchestrator.effectiveErgFTP(currentAltitude: currentEffectiveAltitude)
    }
    
    /// True when ERG targets are actively scaled away from `settings.userFTP` due to altitude.
    public var isAltitudeErgScalingActive: Bool {
        guard settings.scaleErgToAltitude else { return false }
        return abs(effectiveErgFTP - settings.userFTP) >= 1.0
    }
    
    public var canSkipStep: Bool {
        guard let workout = selectedWorkout, !workout.steps.isEmpty else { return false }
        return currentStepIndex < workout.steps.count - 1
    }
    
    public var canRestartOrGoPreviousStep: Bool {
        guard let workout = selectedWorkout, !workout.steps.isEmpty else { return false }
        return currentStepIndex > 0 || timeInStep > 1.0
    }
    
    /// Jumps immediately to the start of the next step in the active structured workout.
    public func skipCurrentStep() {
        guard let workout = selectedWorkout, currentStepIndex < workout.steps.count - 1 else { return }
        jumpToStep(index: currentStepIndex + 1, in: workout)
    }
    
    /// Restarts the current step if more than 5 seconds have elapsed, or jumps to the previous step otherwise.
    public func previousOrRestartStep() {
        guard let workout = selectedWorkout, !workout.steps.isEmpty else { return }
        let targetIndex = (timeInStep > 5.0 || currentStepIndex == 0) ? currentStepIndex : (currentStepIndex - 1)
        jumpToStep(index: targetIndex, in: workout)
    }
    
    /// Extends the active structured workout step by `seconds` (default +60s).
    public func extendCurrentStep(by seconds: TimeInterval = 60) {
        guard seconds > 0, let workout = selectedWorkout, currentStepIndex < workout.steps.count else { return }
        var updatedSteps = workout.steps
        updatedSteps[currentStepIndex].duration += seconds
        selectedWorkout = StructuredWorkout(
            id: workout.id,
            name: workout.name,
            description: workout.description,
            steps: updatedSteps
        )
        WorkoutFeedback.adjustment()
    }
    
    private func jumpToStep(index targetIndex: Int, in workout: StructuredWorkout) {
        guard targetIndex >= 0, targetIndex < workout.steps.count else { return }
        let targetStartTime = workout.steps.prefix(targetIndex).reduce(0.0) { $0 + $1.duration }
        workoutTimeOffset = targetStartTime - workoutElapsedTime
        lastCountdownSecond = nil
        setpointCalculator.resetTiming()
        
        let output = stateMachine.update(elapsedTime: effectiveWorkoutTime, workout: workout)
        currentStepIndex = output.stepIndex
        timeInStep = output.timeInStep
        
        if isRecording && !isPaused {
            lapManager.startNewLap(type: output.currentStep?.type ?? .work, at: currentNominalTime())
        }
        WorkoutFeedback.stepTransition(audioEnabled: settings.audioCuesEnabled)
    }
    
    @MainActor
    private func tick() {
        let currentTime = now()
        let altitude = locationProvider.currentAltitude ?? settings.altitudeOverride
        let nominalTime = currentNominalTime(fallback: currentTime)
        
        // 1. Capture and drain RR intervals per distinct HR sensor to avoid cross-contamination or leaks
        let rrIntervalsA: [Double]
        let rrIntervalsB: [Double]
        if let hrA = recorderA.hrSource, let hrB = recorderB.hrSource, hrA.id == hrB.id {
            let sharedRR = hrA.latestRRIntervals
            hrA.latestRRIntervals.removeAll()
            rrIntervalsA = sharedRR
            rrIntervalsB = sharedRR
        } else {
            let rrA = recorderA.hrSource?.latestRRIntervals ?? []
            recorderA.hrSource?.latestRRIntervals.removeAll()
            let rrB = recorderB.hrSource?.latestRRIntervals ?? []
            recorderB.hrSource?.latestRRIntervals.removeAll()
            rrIntervalsA = recorderA.hrSource != nil ? rrA : rrB
            rrIntervalsB = recorderB.hrSource != nil ? rrB : rrA
        }
        
        guard isLoaded else { return }
        
        // Auto-start recording when pedaling is detected (if enabled in Settings)
        if !isRecording && settings.autoStartOnPedaling {
            let activePower = (recorderA.powerSource?.cyclingPower ?? 0) + (recorderB.powerSource?.cyclingPower ?? 0)
            let activeCadence = (recorderA.cadenceSource?.cadence ?? 0) + (recorderB.cadenceSource?.cadence ?? 0)
            if activePower > 0 || activeCadence > 0 {
                startRecording()
            }
        }
        
        if isRecording && !isPaused {
            let delta = max(0.0, workoutElapsedTime - lastRecordedElapsedTime)
            lastRecordedElapsedTime = workoutElapsedTime
            lapManager.recordTick(delta: delta > 0 ? delta : 1.0)
        }
        
        let output = stateMachine.update(elapsedTime: effectiveWorkoutTime, workout: selectedWorkout)
        currentStepIndex = output.stepIndex
        timeInStep = output.timeInStep
        
        if output.didTransitionStep && isRecording && !isPaused {
            lapManager.startNewLap(type: output.currentStep?.type ?? .work, at: nominalTime)
            lastCountdownSecond = nil
            WorkoutFeedback.stepTransition(audioEnabled: settings.audioCuesEnabled)
        } else if isRecording && !isPaused, let step = output.currentStep, output.nextStep != nil {
            let remaining = Int(ceil(step.duration - output.timeInStep))
            if (1...3).contains(remaining) && lastCountdownSecond != remaining {
                lastCountdownSecond = remaining
                WorkoutFeedback.countdownTick(audioEnabled: settings.audioCuesEnabled)
            }
        }
        
        // 2. Pulse both recorders using the aligned nominal time and up-to-date lap state
        let lapStart = lapManager.currentLap?.startTime
        let lapDuration = lapManager.currentLap?.duration ?? 0
        recorderA.pulse(time: nominalTime, altitude: altitude, rrIntervals: rrIntervalsA, lapStartTime: lapStart, lapDuration: lapDuration)
        recorderB.pulse(time: nominalTime, altitude: altitude, rrIntervals: rrIntervalsB, lapStartTime: lapStart, lapDuration: lapDuration)
        
        // Periodic crash-recovery checkpointing during active recording
        if isRecording && !isPaused, recoveryStore != nil {
            recordedTicksSinceAutosave += 1
            if recordedTicksSinceAutosave >= autosaveIntervalTicks {
                recordedTicksSinceAutosave = 0
                scheduleRecoveryAutosave()
            }
        }
        
        if output.isFinished {
            if isRecording {
                stopWorkout()
            }
            return
        }
        
        // Do not keep driving ERG/HR PID while paused (prevents resistance windup during breaks)
        guard !isPaused else { return }
        
        let primaryHRSource = recorderA.hrSource ?? recorderB.hrSource
        let currentHR = primaryHRSource?.heartRate
        let externalPowerSource = recorderA.powerSource
        let trainerID = trainerController.trainer?.id
        let isDistinctExternalMeter = (externalPowerSource != nil && trainerID != nil && externalPowerSource?.id != trainerID)
        let currentCadence = recorderA.cadenceSource?.cadence ?? recorderB.cadenceSource?.cadence
        let livePower = recorderA.powerSource?.cyclingPower ?? recorderB.powerSource?.cyclingPower
        let isPedaling: Bool = {
            if let cadence = currentCadence {
                return cadence >= 40
            }
            if let power = livePower {
                return power > 0
            }
            return true
        }()
        let hOutput = hardwareOrchestrator.update(
            selectedWorkout: selectedWorkout,
            freeRideMode: freeRideControlMode,
            manualTargetPower: manualTargetPower,
            manualTargetHR: manualTargetHR,
            resistanceLevel: resistanceLevel,
            ergModeEnabled: ergModeEnabled,
            workoutStep: output.currentStep,
            nextStep: output.nextStep,
            timeInStep: output.timeInStep,
            isFinished: output.isFinished,
            difficultyScale: workoutDifficultyScale,
            currentHR: currentHR,
            currentAltitude: altitude,
            externalPowerWatts: externalPowerSource?.cyclingPower,
            currentCadenceRPM: currentCadence,
            isExternalMeterDistinctFromTrainer: isDistinctExternalMeter,
            isPedaling: isPedaling,
            isStandby: !isRecording,
            livePowerWatts: livePower
        )
        
        currentTargetPower = hOutput.power
        currentTargetHR = hOutput.hr
    }
    
    public func stopWorkout() {
        let stopNominalTime = currentNominalTime()
        let finalElapsedTime = workoutElapsedTime
        lapManager.closeCurrentLap(at: stopNominalTime)
        let finalLaps = laps
        
        isRecording = false
        isLoaded = false
        isPaused = false
        isSaving = true
        
        recorderA.isRecording = false
        recorderB.isRecording = false
        
        setpointCalculator.reset()
        sessionTimer.stop()
        
        saveTask = Task { @MainActor in
            defer { isSaving = false }
            var files: [URL] = []
            var reportedError: AppError?
            
            let workoutName = selectedWorkout?.name ?? "FreeRide"
            let bothActive = recorderA.hasAnySensor && recorderB.hasAnySensor
            
            let metaA = ExportMetadata(
                workoutName: workoutName,
                powerMeterName: recorderA.powerSource?.name,
                hrmName: recorderA.hrSource?.name,
                setLabel: bothActive ? "SetA" : nil
            )
            
            let metaB = ExportMetadata(
                workoutName: workoutName,
                powerMeterName: recorderB.powerSource?.name,
                hrmName: recorderB.hrSource?.name,
                setLabel: bothActive ? "SetB" : nil
            )
            
            if recorderA.hasAnySensor {
                do {
                    files.append(contentsOf: try recorderA.stop(metadata: metaA, laps: finalLaps))
                } catch let error as AppError {
                    reportedError = error
                } catch {
                    reportedError = .unknown(error.localizedDescription)
                }
            }
            
            if recorderB.hasAnySensor {
                do {
                    files.append(contentsOf: try recorderB.stop(metadata: metaB, laps: finalLaps))
                } catch let error as AppError {
                    reportedError = reportedError ?? error
                } catch {
                    reportedError = reportedError ?? .unknown(error.localizedDescription)
                }
            }
            
            self.exportedFiles = files
            if let recoveryStore {
                await recoveryStore.clear()
                self.pendingRecoverySnapshot = nil
            }
            
            if let error = reportedError, files.isEmpty {
                errorManager.report(error)
            } else if files.isEmpty && finalElapsedTime < 10 {
                errorManager.report(.workout(.sessionTooShort))
            } else if let error = reportedError {
                // One recorder succeeded while the other failed; still inform the user
                errorManager.report(error)
            }
        }
    }
    
    /// Awaits completion of any in-flight export triggered by `stopWorkout()` (for deterministic testing).
    public func waitForPendingSave() async {
        await saveTask?.value
    }
    
    /// Awaits any in-flight autosave checkpoint write (for deterministic testing).
    public func waitForPendingAutosave() async {
        await autosaveTask?.value
    }
    
    /// Checks disk for an interrupted workout snapshot from a previous run.
    public func checkForPendingRecovery() async {
        guard let recoveryStore, !isRecording, !isLoaded else { return }
        pendingRecoverySnapshot = await recoveryStore.load()
    }
    
    /// Exports `.fit`/`.tcx` files from a pending crash-recovery snapshot and opens the Session Summary.
    public func recoverPendingSession(outputDirectory: URL? = nil) async {
        guard let recoveryStore, let snapshot = pendingRecoverySnapshot else { return }
        isSaving = true
        defer { isSaving = false }
        
        do {
            let files = try await recoveryStore.exportRecoveredFiles(from: snapshot, outputDirectory: outputDirectory)
            let metricsSettings = MetricsSettings(userFTP: snapshot.userFTP, userWeight: snapshot.userWeight, ftpAltitude: settings.ftpAltitude)
            if !snapshot.trackpointsA.isEmpty {
                recorderA.trackpoints = snapshot.trackpointsA
                let (metrics, _) = DataFieldEngine.calculate(from: snapshot.trackpointsA, settings: metricsSettings)
                recorderA.engine.calculatedMetrics = metrics
            }
            if !snapshot.trackpointsB.isEmpty {
                recorderB.trackpoints = snapshot.trackpointsB
                let (metrics, _) = DataFieldEngine.calculate(from: snapshot.trackpointsB, settings: metricsSettings)
                recorderB.engine.calculatedMetrics = metrics
            }
            self.exportedFiles = files
            self.pendingRecoverySnapshot = nil
        } catch let error as AppError {
            errorManager.report(error)
        } catch {
            errorManager.report(.export(.failedToGenerate(error.localizedDescription)))
        }
    }
    
    /// Permanently discards a pending crash-recovery snapshot.
    public func discardPendingRecovery() async {
        guard let recoveryStore else { return }
        await recoveryStore.clear()
        pendingRecoverySnapshot = nil
    }
    
    private func scheduleRecoveryAutosave() {
        guard let recoveryStore else { return }
        let snapshot = SessionRecoverySnapshot(
            workoutName: selectedWorkout?.name ?? "FreeRide",
            startTime: sessionStartTime ?? now(),
            savedAt: now(),
            laps: laps,
            trackpointsA: recorderA.trackpoints,
            trackpointsB: recorderB.trackpoints,
            powerMeterNameA: recorderA.powerSource?.name,
            hrmNameA: recorderA.hrSource?.name,
            powerMeterNameB: recorderB.powerSource?.name,
            hrmNameB: recorderB.hrSource?.name,
            userFTP: settings.userFTP,
            userWeight: settings.userWeight
        )
        guard snapshot.hasData else { return }
        autosaveTask?.cancel()
        autosaveTask = Task {
            try? await recoveryStore.save(snapshot)
        }
    }
    
    private func clearRecoveryCheckpoint() {
        guard let recoveryStore else { return }
        autosaveTask?.cancel()
        autosaveTask = Task {
            await recoveryStore.clear()
        }
    }
    
    public var currentWorkoutStep: WorkoutStep? {
        guard let workout = selectedWorkout, currentStepIndex < workout.steps.count else { return nil }
        return workout.steps[currentStepIndex]
    }
}
