import Foundation

public struct PhysicsUtilities {
    /// Estimated speed in m/s based on Power (W) and Weight (kg)
    /// Simple physics model assuming flat road, no wind, and typical rolling resistance/drag.
    nonisolated public static func estimateSpeed(power: Double, totalWeight: Double) -> Double {
        guard power > 0 else { return 0 }
        
        // Constants for a typical road bike on flats
        let frontalArea = Constants.Physics.frontalArea
        let dragCoefficient = Constants.Physics.dragCoefficient
        let airDensity = Constants.Physics.airDensity
        let rollingResistanceCoeff = Constants.Physics.rollingResistanceCoeff
        let gravity = Constants.Physics.gravity
        
        // P = (Rolling Resistance + Drag) * Speed
        // P = (Crr * m * g + 0.5 * Cd * A * rho * v^2) * v
        // This is a cubic equation: v^3 * (0.5*Cd*A*rho) + v * (Crr*m*g) - P = 0
        
        let a = 0.5 * dragCoefficient * frontalArea * airDensity
        let b = rollingResistanceCoeff * totalWeight * gravity
        
        // Simple iterative solver for v (Newton's method or binary search)
        var v = 5.0 // start guess 18km/h
        for _ in 0..<5 {
            let f = a * pow(v, 3) + b * v - power
            let df = 3 * a * pow(v, 2) + b
            v = v - f / df
        }
        
        return max(0, v)
    }
    
    /// Advances virtual cycling speed (m/s) over `dt` seconds with realistic translational inertia
    /// using Newton's 2nd law: `a = (F_power - F_rolling - F_aero) / totalWeight`.
    ///
    /// At steady power this converges to `estimateSpeed(power:totalWeight:)`, while surges ramp
    /// smoothly and brief coasting (0 W) decays naturally instead of dropping immediately to zero.
    nonisolated public static func stepSpeed(
        currentSpeed: Double,
        power: Double,
        totalWeight: Double,
        dt: TimeInterval
    ) -> Double {
        guard totalWeight > 0, dt > 0 else { return max(0, currentSpeed) }
        
        let clampedPower = max(0, power)
        let clampedDt = min(dt, 10.0)
        let substeps = max(1, Int((clampedDt / 0.1).rounded()))
        let h = clampedDt / Double(substeps)
        
        let dragFactor = 0.5 * Constants.Physics.dragCoefficient * Constants.Physics.frontalArea * Constants.Physics.airDensity
        let rollingForce = Constants.Physics.rollingResistanceCoeff * totalWeight * Constants.Physics.gravity
        let maxLaunchForce = totalWeight * 4.0 // Caps low-speed launch torque (~4 m/s² max acceleration)
        let stopThresholdMS = 0.4 // ~1.4 km/h clean stop threshold while coasting
        
        var v = max(0, currentSpeed)
        for _ in 0..<substeps {
            let resistiveForce = rollingForce + dragFactor * v * v
            let driveForce: Double
            if clampedPower > 0 {
                driveForce = min(clampedPower / max(v, 0.5), maxLaunchForce)
            } else {
                driveForce = 0
            }
            
            let acceleration = (driveForce - resistiveForce) / totalWeight
            v = max(0, v + acceleration * h)
            
            if clampedPower <= 0 && v < stopThresholdMS {
                v = 0
                break
            }
        }
        
        return v
    }
}
