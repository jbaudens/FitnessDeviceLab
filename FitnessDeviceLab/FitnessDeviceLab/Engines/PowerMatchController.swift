import Foundation

/// Closed-loop ERG offset controller ("PowerMatch") that adjusts a smart trainer's commanded
/// target watts so an external crank/pedal power meter holds the intended workout power.
public final class PowerMatchController {
    /// Maximum correction applied above or below the prescribed workout target (watts).
    public let maxOffsetWatts: Double
    /// Low-pass learning rate per 1-second tick.
    public let smoothingAlpha: Double
    /// Maximum offset change per 1-second tick to prevent ERG oscillation.
    public let maxStepPerTick: Double
    /// Minimum cadence required to update the offset (freezes during coasting/stops).
    public let minCadenceRPM: Int
    /// Deadband around target power where no offset adjustment is made (watts).
    public let deadbandWatts: Double
    /// Ticks to wait after a large target power jump before adapting again.
    public let settleTicksAfterJump: Int
    
    public private(set) var smoothedOffset: Double = 0.0
    public private(set) var isActive: Bool = false
    
    private var lastTargetWatts: Int?
    private var remainingSettleTicks: Int = 0
    
    public var currentOffsetWatts: Int {
        Int(round(smoothedOffset))
    }
    
    public init(
        maxOffsetWatts: Double = 40.0,
        smoothingAlpha: Double = 0.25,
        maxStepPerTick: Double = 3.0,
        minCadenceRPM: Int = 40,
        deadbandWatts: Double = 2.0,
        settleTicksAfterJump: Int = 3
    ) {
        self.maxOffsetWatts = maxOffsetWatts
        self.smoothingAlpha = smoothingAlpha
        self.maxStepPerTick = maxStepPerTick
        self.minCadenceRPM = minCadenceRPM
        self.deadbandWatts = deadbandWatts
        self.settleTicksAfterJump = settleTicksAfterJump
    }
    
    public func reset() {
        smoothedOffset = 0.0
        isActive = false
        lastTargetWatts = nil
        remainingSettleTicks = 0
    }
    
    /// Computes the PowerMatch-adjusted trainer command given the prescribed workout target
    /// and the external power meter's live telemetry.
    public func adjustTarget(
        prescribedWatts: Int,
        externalPowerWatts: Int?,
        cadenceRPM: Int?,
        isExternalMeterDistinctFromTrainer: Bool,
        isEnabled: Bool
    ) -> Int {
        guard isEnabled, isExternalMeterDistinctFromTrainer, prescribedWatts > 0 else {
            isActive = false
            return prescribedWatts
        }
        
        isActive = true
        
        // Pause adaptation briefly after large interval power jumps so trainer flywheel can settle
        if let previous = lastTargetWatts, abs(prescribedWatts - previous) >= 15 {
            remainingSettleTicks = settleTicksAfterJump
        }
        lastTargetWatts = prescribedWatts
        
        if remainingSettleTicks > 0 {
            remainingSettleTicks -= 1
            return max(0, prescribedWatts + currentOffsetWatts)
        }
        
        // Freeze offset during coasting or sensor dropout without unwinding it
        guard let actualPower = externalPowerWatts, actualPower > 0 else {
            return max(0, prescribedWatts + currentOffsetWatts)
        }
        if let cadence = cadenceRPM, cadence < minCadenceRPM {
            return max(0, prescribedWatts + currentOffsetWatts)
        }
        
        let error = Double(prescribedWatts - actualPower)
        if abs(error) > deadbandWatts {
            let rawStep = error * smoothingAlpha
            let clampedStep = max(-maxStepPerTick, min(maxStepPerTick, rawStep))
            smoothedOffset = max(-maxOffsetWatts, min(maxOffsetWatts, smoothedOffset + clampedStep))
        }
        
        return max(0, prescribedWatts + currentOffsetWatts)
    }
}
