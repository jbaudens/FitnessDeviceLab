import Foundation

/// A focused calculator to determine the specific wattage setpoint to be sent to a smart trainer.
/// This handles the logic of "how to achieve the goal" (e.g., smoothed velocity PI for HR ERG, look-ahead for transitions).
public class TrainerSetpointCalculator {
    /// Current operational state of the heart-rate ERG control loop.
    public nonisolated enum HRControlStatus: Equatable, Sendable {
        case inactive
        case active
        case standby
        case coasting
        case sensorLost(seconds: Int)
    }
    
    public struct Input {
        /// The current active step in the workout.
        public let currentStep: WorkoutStep
        /// The next upcoming step (if any) to allow for anticipatory logic.
        public let nextStep: WorkoutStep?
        /// How far into the current step we are (seconds).
        public let timeInStep: TimeInterval
        /// Whether the workout has reached its end.
        public let isFinished: Bool
        /// The user's Functional Threshold Power.
        public let ftp: Double
        /// The user's Lactate Threshold Heart Rate.
        public let lthr: Double
        /// Current workout difficulty multiplier (0.5 to 2.0).
        public let difficultyScale: Double
        /// The latest heart rate reading from the primary sensor.
        public let currentHR: Int?
        /// Whether the rider is currently pedaling (false freezes HR adaptation to prevent coasting windup).
        public let isPedaling: Bool
        /// Whether the session is loaded in Standby before recording has started.
        public let isStandby: Bool
        /// How many seconds before a step transition to start the ramp (trainer responsiveness).
        public let lookaheadSeconds: Double = 2.0
        
        public init(
            currentStep: WorkoutStep,
            nextStep: WorkoutStep?,
            timeInStep: TimeInterval,
            isFinished: Bool,
            ftp: Double,
            lthr: Double,
            difficultyScale: Double,
            currentHR: Int?,
            isPedaling: Bool = true,
            isStandby: Bool = false
        ) {
            self.currentStep = currentStep
            self.nextStep = nextStep
            self.timeInStep = timeInStep
            self.isFinished = isFinished
            self.ftp = ftp
            self.lthr = lthr
            self.difficultyScale = difficultyScale
            self.currentHR = currentHR
            self.isPedaling = isPedaling
            self.isStandby = isStandby
        }
    }
    
    // MARK: - HR Control State
    
    public private(set) var hrControlStatus: HRControlStatus = .inactive
    
    private var currentControlWatts: Double?
    private var lastCommandedWatts: Double?
    private var lastError: Double = 0
    private var hasErrorSampleForTarget: Bool = false
    private var lastUpdate: Date?
    private var filteredHR: Double?
    private var activeHRTarget: Double?
    private var hrDropoutSeconds: TimeInterval = 0
    
    // Smoothed velocity-form PI parameters (scaled by FTP / 100)
    private let kp: Double = 1.2
    private let ki: Double = 0.08
    private let hrEmaAlpha: Double = 0.25
    private let hrDeadbandBPM: Double = 1.5
    private let maxSlewRateFTPPerSec: Double = 0.03
    private let hrDropoutEaseDelaySeconds: TimeInterval = 15.0
    private let hrDropoutEaseFTPPerSec: Double = 0.02
    private let now: () -> Date
    
    public init(now: @escaping () -> Date = Date.init) {
        self.now = now
    }
    
    public func reset() {
        resetHRControl()
    }
    
    /// Clears all HR ERG controller state when exiting HR mode or ending a session.
    public func resetHRControl() {
        currentControlWatts = nil
        lastCommandedWatts = nil
        lastError = 0
        hasErrorSampleForTarget = false
        lastUpdate = nil
        filteredHR = nil
        activeHRTarget = nil
        hrDropoutSeconds = 0
        hrControlStatus = .inactive
    }
    
    /// Resets timing and derivative state across pauses without discarding the current control wattage.
    public func resetTiming() {
        lastUpdate = nil
        lastError = 0
        hasErrorSampleForTarget = false
    }
    
    /// Calculates target watts for Free Ride HR ERG mode using the unified smoothed PI controller.
    public func calculateManualHR(
        targetHR: Double,
        currentHR: Int?,
        ftp: Double,
        lthr: Double = 170.0,
        seedWatts: Double? = nil,
        isPedaling: Bool = true,
        isStandby: Bool = false
    ) -> Int? {
        let watts = updateHRControl(
            targetHR: targetHR,
            lthr: lthr,
            ftp: ftp,
            currentHR: currentHR,
            seedWatts: seedWatts,
            isPedaling: isPedaling,
            isStandby: isStandby,
            carryOverOnTargetChange: true
        )
        lastCommandedWatts = watts
        return Int(round(watts))
    }
    
    public func calculate(input: Input) -> Int? {
        guard !input.isFinished else {
            reset()
            return nil
        }
        
        // 1. Determine the "Goal" Strategy
        let strategyWatts: Double
        
        if let hrPercent = input.currentStep.targetHeartRatePercent {
            let scaledHRPercent = hrPercent * input.difficultyScale
            let targetHR = scaledHRPercent * input.lthr
            strategyWatts = updateHRControl(
                targetHR: targetHR,
                lthr: input.lthr,
                ftp: input.ftp,
                currentHR: input.currentHR,
                seedWatts: nil,
                isPedaling: input.isPedaling,
                isStandby: input.isStandby,
                carryOverOnTargetChange: false
            )
        } else {
            // Power Mode — reset HR state so re-entering an HR step starts cleanly
            resetHRControl()
            strategyWatts = (input.currentStep.powerAt(time: input.timeInStep) ?? 0) * input.difficultyScale * input.ftp
        }
        
        // 2. Apply Hardware Adjustments (Anticipatory Logic)
        var commandedWatts = strategyWatts
        
        if let next = input.nextStep {
            let timeRemaining = input.currentStep.duration - input.timeInStep
            
            if input.lookaheadSeconds > 0 && timeRemaining <= input.lookaheadSeconds {
                let nextStartPower: Double
                if let nextHRPercent = next.targetHeartRatePercent {
                    nextStartPower = expectedPowerForHR(hrPercent: nextHRPercent * input.difficultyScale, ftp: input.ftp)
                } else {
                    nextStartPower = (next.targetPowerPercent ?? 0) * input.difficultyScale * input.ftp
                }
                
                let blendFactor = min(1.0, max(0.0, 1.0 - (timeRemaining / input.lookaheadSeconds)))
                commandedWatts = strategyWatts + (nextStartPower - strategyWatts) * blendFactor
            }
        }
        
        lastCommandedWatts = commandedWatts
        return Int(round(commandedWatts))
    }
    
    // MARK: - Unified HR ERG PI Controller
    
    private func updateHRControl(
        targetHR: Double,
        lthr: Double,
        ftp: Double,
        currentHR: Int?,
        seedWatts: Double?,
        isPedaling: Bool,
        isStandby: Bool,
        carryOverOnTargetChange: Bool
    ) -> Double {
        let safeFTP = max(1.0, ftp)
        let safeLTHR = max(1.0, lthr)
        let minWatts = max(25.0, min(50.0, safeFTP * 0.30))
        let maxWatts = max(minWatts, safeFTP * 1.50)
        let expectedPower = expectedPowerForHR(hrPercent: targetHR / safeLTHR, ftp: safeFTP)
        let hasValidHR = (currentHR ?? 0) > 0
        
        // 1. Initialization & Target Change
        if activeHRTarget == nil {
            let initial: Double
            if let seed = seedWatts, seed > 0 {
                initial = seed
            } else if hasValidHR {
                initial = expectedPower
            } else {
                // Safe conservative baseline when entering HR ERG without an active HR reading
                initial = safeFTP * 0.50
            }
            currentControlWatts = clamp(initial, minWatts, maxWatts)
            activeHRTarget = targetHR
            hasErrorSampleForTarget = false
            hrDropoutSeconds = 0
        } else if activeHRTarget != targetHR {
            if !carryOverOnTargetChange, let blended = lastCommandedWatts {
                // Preserve any lookahead ramp across structured HR-to-HR step transitions
                currentControlWatts = clamp(blended, minWatts, maxWatts)
            }
            activeHRTarget = targetHR
            hasErrorSampleForTarget = false
        }
        
        let currentWatts = currentControlWatts ?? clamp(expectedPower, minWatts, maxWatts)
        
        // 2. Freeze Adaptation During Standby or Coasting (Anti-Windup)
        if isStandby {
            hrControlStatus = .standby
            lastUpdate = nil
            hasErrorSampleForTarget = false
            return currentWatts
        }
        
        if !isPedaling {
            hrControlStatus = .coasting
            lastUpdate = nil
            hasErrorSampleForTarget = false
            return currentWatts
        }
        
        // Compute bounded dt only while actively controlling
        let currentTime = now()
        let rawDt = lastUpdate.map { currentTime.timeIntervalSince($0) } ?? 1.0
        let dt = min(max(rawDt, 0.1), 5.0)
        lastUpdate = currentTime
        
        // 3. Sensor Dropout Hold -> Gentle Safety Ramp-Down
        guard let hrRaw = currentHR, hrRaw > 0 else {
            hrDropoutSeconds += dt
            hrControlStatus = .sensorLost(seconds: Int(hrDropoutSeconds))
            hasErrorSampleForTarget = false
            
            if hrDropoutSeconds >= hrDropoutEaseDelaySeconds {
                let recoveryWatts = clamp(safeFTP * 0.50, minWatts, maxWatts)
                if currentWatts > recoveryWatts {
                    let easeStep = max(2.0, safeFTP * hrDropoutEaseFTPPerSec) * dt
                    let eased = max(recoveryWatts, currentWatts - easeStep)
                    currentControlWatts = eased
                    return eased
                }
            }
            return currentWatts
        }
        
        hrDropoutSeconds = 0
        hrControlStatus = .active
        
        // 4. EMA-Smoothed HR & Deadband
        let hr: Double
        if let filtered = filteredHR {
            hr = Double(hrRaw) * hrEmaAlpha + filtered * (1.0 - hrEmaAlpha)
        } else {
            hr = Double(hrRaw)
        }
        filteredHR = hr
        
        let error = targetHR - hr
        if abs(error) <= hrDeadbandBPM {
            lastError = error
            hasErrorSampleForTarget = true
            return currentWatts
        }
        
        // 5. Velocity-Form PI With Zero Tick-1 Derivative Kick & Slew-Rate Cap
        let errorChange: Double
        if hasErrorSampleForTarget {
            errorChange = error - lastError
        } else {
            errorChange = 0.0
            hasErrorSampleForTarget = true
        }
        lastError = error
        
        let fitnessScale = safeFTP / 100.0
        let pTerm = errorChange * kp * fitnessScale
        let iTerm = error * ki * dt * fitnessScale
        
        var gainMultiplier = 1.0
        if error > 0 && currentWatts > expectedPower + (safeFTP * 0.05) {
            gainMultiplier = 0.3
        } else if error < -2.0 {
            gainMultiplier = 1.5
        }
        
        let maxStep = max(3.0, safeFTP * maxSlewRateFTPPerSec) * dt
        let rawAdjustment = (pTerm + iTerm) * gainMultiplier
        let clampedAdjustment = clamp(rawAdjustment, -maxStep, maxStep)
        
        var nextWatts = currentWatts + clampedAdjustment
        let relativeCap = min(maxWatts, max(minWatts, expectedPower + (safeFTP * 0.30)))
        if nextWatts > relativeCap {
            // Ease down smoothly toward the cap rather than snapping downward on step/mode changes
            nextWatts = max(relativeCap, currentWatts - maxStep)
        }
        nextWatts = clamp(nextWatts, minWatts, maxWatts)
        
        currentControlWatts = nextWatts
        return nextWatts
    }
    
    // MARK: - Helpers
    
    /// Piecewise-linear mapping from Joe Friel `% LTHR` to Coggan `% FTP` without zone-boundary cliffs.
    internal func expectedPowerForHR(hrPercent: Double, ftp: Double) -> Double {
        let anchors: [(hr: Double, power: Double)] = [
            (0.60, 0.35),
            (0.70, 0.45),
            (0.82, 0.55), // Z1 / Z2
            (0.89, 0.75), // Z2 / Z3
            (0.94, 0.90), // Z3 / Z4
            (1.00, 1.00), // LTHR <-> FTP
            (1.03, 1.20), // Z5 / Z6
            (1.06, 1.50)  // Z6 / Z7
        ]
        
        guard let first = anchors.first, let last = anchors.last else {
            return ftp * 0.50
        }
        if hrPercent <= first.hr { return first.power * ftp }
        if hrPercent >= last.hr { return last.power * ftp }
        
        for idx in 0..<(anchors.count - 1) {
            let low = anchors[idx]
            let high = anchors[idx + 1]
            if hrPercent >= low.hr && hrPercent <= high.hr {
                let t = (hrPercent - low.hr) / (high.hr - low.hr)
                let powerPercent = low.power + (high.power - low.power) * t
                return powerPercent * ftp
            }
        }
        
        return last.power * ftp
    }
    
    private func clamp(_ value: Double, _ lower: Double, _ upper: Double) -> Double {
        min(upper, max(lower, value))
    }
}
