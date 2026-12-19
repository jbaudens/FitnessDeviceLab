import Foundation

public class HardwareOrchestrator {
    private let trainerController: TrainerController
    private let setpointCalculator: TrainerSetpointCalculator
    private let powerMatchController: PowerMatchController
    private let settings: SettingsProvider
    
    public var powerMatchOffsetWatts: Int { powerMatchController.currentOffsetWatts }
    public var isPowerMatchActive: Bool { powerMatchController.isActive }
    public var hrControlStatus: TrainerSetpointCalculator.HRControlStatus { setpointCalculator.hrControlStatus }
    
    public init(
        trainerController: TrainerController,
        setpointCalculator: TrainerSetpointCalculator,
        settings: SettingsProvider,
        powerMatchController: PowerMatchController = PowerMatchController()
    ) {
        self.trainerController = trainerController
        self.setpointCalculator = setpointCalculator
        self.settings = settings
        self.powerMatchController = powerMatchController
    }
    
    public func resetPowerMatch() {
        powerMatchController.reset()
    }
    
    /// Computes the effective FTP used for ERG power targets, optionally scaling for current altitude.
    public func effectiveErgFTP(currentAltitude: Double?) -> Double {
        guard settings.scaleErgToAltitude, let altitude = currentAltitude else {
            return settings.userFTP
        }
        let homeRatio = DataFieldEngine.getAltitudeRatio(meters: settings.ftpAltitude)
        let currentRatio = DataFieldEngine.getAltitudeRatio(meters: altitude)
        let seaLevelFTP = settings.userFTP / homeRatio
        return max(1.0, seaLevelFTP * currentRatio)
    }
    
    public func update(
        selectedWorkout: StructuredWorkout?,
        freeRideMode: FreeRideControlMode,
        manualTargetPower: Int,
        manualTargetHR: Int,
        resistanceLevel: Double,
        ergModeEnabled: Bool,
        workoutStep: WorkoutStep?,
        nextStep: WorkoutStep?,
        timeInStep: TimeInterval,
        isFinished: Bool,
        difficultyScale: Double,
        currentHR: Int?,
        currentAltitude: Double? = nil,
        externalPowerWatts: Int? = nil,
        currentCadenceRPM: Int? = nil,
        isExternalMeterDistinctFromTrainer: Bool = false,
        isPedaling: Bool = true,
        isStandby: Bool = false,
        livePowerWatts: Int? = nil
    ) -> (power: Int?, hr: Int?) {
        let ftp = effectiveErgFTP(currentAltitude: currentAltitude)
        let lthr = Double(settings.userLTHR)
        
        if let step = workoutStep {
            // Structured Workout Logic
            let isHRStep = step.targetHeartRatePercent != nil
            let targetPower: Int?
            let targetHR: Int?
            
            if let hrPercent = step.targetHeartRatePercent {
                targetHR = Int(round(hrPercent * difficultyScale * lthr))
                targetPower = nil
            } else {
                targetPower = Int(round((step.powerAt(time: timeInStep) ?? 0) * difficultyScale * ftp))
                targetHR = nil
            }
            
            if ergModeEnabled {
                let input = TrainerSetpointCalculator.Input(
                    currentStep: step,
                    nextStep: nextStep,
                    timeInStep: timeInStep,
                    isFinished: isFinished,
                    ftp: ftp,
                    lthr: lthr,
                    difficultyScale: difficultyScale,
                    currentHR: currentHR,
                    isPedaling: isPedaling,
                    isStandby: isStandby
                )
                
                if let targetWatts = setpointCalculator.calculate(input: input) {
                    // Bypass nested PowerMatch during HR ERG (HR loop is already closed-loop)
                    let commandedWatts: Int
                    if isHRStep {
                        powerMatchController.reset()
                        commandedWatts = targetWatts
                    } else {
                        commandedWatts = powerMatchController.adjustTarget(
                            prescribedWatts: targetWatts,
                            externalPowerWatts: externalPowerWatts,
                            cadenceRPM: currentCadenceRPM,
                            isExternalMeterDistinctFromTrainer: isExternalMeterDistinctFromTrainer,
                            isEnabled: settings.powerMatchEnabled
                        )
                    }
                    trainerController.setTargetPower(commandedWatts)
                    return (power: isHRStep ? targetWatts : targetPower, hr: targetHR)
                }
            } else {
                setpointCalculator.resetHRControl()
                trainerController.setResistanceLevel(resistanceLevel)
            }
            return (power: targetPower, hr: targetHR)
            
        } else {
            // Free Ride Logic
            switch freeRideMode {
            case .resistance:
                setpointCalculator.resetHRControl()
                trainerController.setResistanceLevel(resistanceLevel)
                return (power: nil, hr: nil)
            case .power:
                setpointCalculator.resetHRControl()
                let commandedWatts = powerMatchController.adjustTarget(
                    prescribedWatts: manualTargetPower,
                    externalPowerWatts: externalPowerWatts,
                    cadenceRPM: currentCadenceRPM,
                    isExternalMeterDistinctFromTrainer: isExternalMeterDistinctFromTrainer,
                    isEnabled: settings.powerMatchEnabled
                )
                trainerController.setTargetPower(commandedWatts)
                return (power: manualTargetPower, hr: nil)
            case .heartRate:
                powerMatchController.reset()
                let seedWatts: Double? = {
                    if let live = livePowerWatts, live > 0 { return Double(live) }
                    return nil
                }()
                let targetWatts = setpointCalculator.calculateManualHR(
                    targetHR: Double(manualTargetHR),
                    currentHR: currentHR,
                    ftp: ftp,
                    lthr: lthr,
                    seedWatts: seedWatts,
                    isPedaling: isPedaling,
                    isStandby: isStandby
                )
                if let watts = targetWatts {
                    trainerController.setTargetPower(watts)
                }
                return (power: targetWatts, hr: manualTargetHR)
            }
        }
    }
}
