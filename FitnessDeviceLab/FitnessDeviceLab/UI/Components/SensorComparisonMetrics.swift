import SwiftUI

/// Visual agreement severity used to color-code Set A vs Set B sensor deltas.
public enum DeltaSeverity: Equatable, Sendable {
    case good
    case caution
    case divergent
    case neutral
    
    public var color: Color {
        switch self {
        case .good: return .green
        case .caution: return .orange
        case .divergent: return .red
        case .neutral: return .secondary
        }
    }
}

/// Summary badge shown in the live dual-sensor comparison bar.
public struct ComparisonBadgeItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let label: String
    public let primaryText: String
    public let secondaryText: String
    public let severity: DeltaSeverity
    
    public init(id: String, label: String, primaryText: String, secondaryText: String, severity: DeltaSeverity) {
        self.id = id
        self.label = label
        self.primaryText = primaryText
        self.secondaryText = secondaryText
        self.severity = severity
    }
}

/// Pure altitude context values displayed in the coach altitude bar.
public struct AltitudeContextSummary: Equatable, Sendable {
    public let elevationText: String
    public let isAtAltitude: Bool
    public let capacityBadgeText: String
    public let localFTP: Int
    public let referenceFTP: Int
    public let referenceFTPLabel: String
    
    public static func compute(
        currentAltitude: Double?,
        ftpAltitude: Double,
        userFTP: Double,
        reference: AltitudePowerReference,
        unitSystem: UnitSystem
    ) -> AltitudeContextSummary {
        let altMeters = max(0, currentAltitude ?? 0)
        let currentRatio = DataFieldEngine.getAltitudeRatio(meters: altMeters)
        let homeRatio = DataFieldEngine.getAltitudeRatio(meters: ftpAltitude)
        
        let slFTP = userFTP / homeRatio
        let localFTP = slFTP * currentRatio
        let refFTP = reference == .seaLevel ? slFTP : userFTP
        
        let displayElevation: String
        if let currentAltitude {
            if unitSystem == .imperial {
                displayElevation = "\(Int(round(currentAltitude * 3.28084))) ft"
            } else {
                displayElevation = "\(Int(round(currentAltitude))) m"
            }
        } else {
            displayElevation = unitSystem == .imperial ? "0 ft" : "0 m"
        }
        
        let penaltyPct = max(0.0, (1.0 - currentRatio) * 100.0)
        let isAtAltitude = penaltyPct >= 0.5
        let capacityBadgeText = isAtAltitude
            ? String(format: "-%.1f%% FTP", penaltyPct)
            : "Sea Level"
        
        return AltitudeContextSummary(
            elevationText: displayElevation,
            isAtAltitude: isAtAltitude,
            capacityBadgeText: capacityBadgeText,
            localFTP: Int(round(localFTP)),
            referenceFTP: Int(round(refFTP)),
            referenceFTPLabel: reference == .seaLevel ? "SL FTP" : "Home FTP"
        )
    }
    
    /// Returns true when current elevation and the selected reference elevation differ by at least 0.5%
    /// equivalent power, preventing 1W GPS/barometer jitter from flickering the hero subtitle.
    public static func hasMeaningfulPowerAdjustment(
        currentAltitude: Double?,
        ftpAltitude: Double,
        reference: AltitudePowerReference
    ) -> Bool {
        let altMeters = max(0, currentAltitude ?? 0)
        let currentRatio = DataFieldEngine.getAltitudeRatio(meters: altMeters)
        let referenceRatio = reference == .seaLevel ? 1.0 : DataFieldEngine.getAltitudeRatio(meters: ftpAltitude)
        let scaleFactor = referenceRatio / currentRatio
        return abs(scaleFactor - 1.0) >= 0.005
    }
    
    /// Formats a stable altitude-adjusted power subtitle (e.g., "SL 215W" or "HOME 210W") when the
    /// altitude ratio differs meaningfully from 1.0, or returns `nil` when adjustment is negligible.
    public static func adjustedPowerSubtitle(
        adjustedPower: Int?,
        currentAltitude: Double?,
        ftpAltitude: Double,
        reference: AltitudePowerReference
    ) -> String? {
        guard hasMeaningfulPowerAdjustment(
            currentAltitude: currentAltitude,
            ftpAltitude: ftpAltitude,
            reference: reference
        ), let adj = adjustedPower else {
            return nil
        }
        return "\(reference.shortLabel) \(adj)W"
    }
}

/// Pure calculation helpers for live Set A vs Set B comparison badges and row deltas.
public enum SensorComparisonCalculator {
    
    /// Builds live comparison delta badges strictly for sensor capabilities shared by both Set A and Set B.
    @MainActor
    public static func liveBadges(recorderA: SessionRecorder, recorderB: SessionRecorder) -> [ComparisonBadgeItem] {
        var badges: [ComparisonBadgeItem] = []
        
        if recorderA.powerSource != nil && recorderB.powerSource != nil {
            let pwr3sA = (recorderA.engine.liveStandard.power3s ?? recorderA.engine.liveStandard.instant ?? recorderA.powerSource?.cyclingPower).map(Double.init)
            let pwr3sB = (recorderB.engine.liveStandard.power3s ?? recorderB.engine.liveStandard.instant ?? recorderB.powerSource?.cyclingPower).map(Double.init)
            badges.append(powerBadge(id: "pwr3s", label: "3s PWR Δ", valueA: pwr3sA, valueB: pwr3sB))
            
            let lapA = recorderA.engine.currentLapMetrics.standard.avgPower
            let lapB = recorderB.engine.currentLapMetrics.standard.avgPower
            badges.append(powerBadge(id: "lapPwr", label: "LAP PWR Δ", valueA: lapA, valueB: lapB))
            
            let avgA = recorderA.engine.calculatedMetrics.standard.avgPower
            let avgB = recorderB.engine.calculatedMetrics.standard.avgPower
            badges.append(powerBadge(id: "avgPwr", label: "AVG PWR Δ", valueA: avgA, valueB: avgB))
        }
        
        if recorderA.hrSource != nil && recorderB.hrSource != nil {
            let hrA = (recorderA.engine.currentHR ?? recorderA.hrSource?.heartRate).map(Double.init)
            let hrB = (recorderB.engine.currentHR ?? recorderB.hrSource?.heartRate).map(Double.init)
            if let a = hrA, let b = hrB {
                let diff = a - b
                let rounded = Int(round(diff))
                let sign = rounded > 0 ? "+" : ""
                badges.append(ComparisonBadgeItem(
                    id: "hr",
                    label: "HR Δ",
                    primaryText: "\(sign)\(rounded)",
                    secondaryText: "bpm",
                    severity: hrSeverity(absDelta: abs(diff))
                ))
            } else {
                badges.append(ComparisonBadgeItem(id: "hr", label: "HR Δ", primaryText: "--", secondaryText: "bpm", severity: .neutral))
            }
        }
        
        if recorderA.cadenceSource != nil && recorderB.cadenceSource != nil {
            let cadA = (recorderA.engine.currentCadence ?? recorderA.cadenceSource?.cadence).map(Double.init)
            let cadB = (recorderB.engine.currentCadence ?? recorderB.cadenceSource?.cadence).map(Double.init)
            if let a = cadA, let b = cadB {
                let diff = a - b
                let rounded = Int(round(diff))
                let sign = rounded > 0 ? "+" : ""
                badges.append(ComparisonBadgeItem(
                    id: "cad",
                    label: "CAD Δ",
                    primaryText: "\(sign)\(rounded)",
                    secondaryText: "rpm",
                    severity: cadenceSeverity(absDelta: abs(diff))
                ))
            } else {
                badges.append(ComparisonBadgeItem(id: "cad", label: "CAD Δ", primaryText: "--", secondaryText: "rpm", severity: .neutral))
            }
        }
        
        return badges
    }
    
    /// Formats a signed Set A − Set B delta string and agreement severity for any `DataFieldType`.
    public static func fieldDelta(
        field: DataFieldType,
        valueA: Double?,
        valueB: Double?,
        unitSystem: UnitSystem = .metric
    ) -> (text: String, severity: DeltaSeverity) {
        if field.isSharedEnvironmentField {
            return ("--", .neutral)
        }
        guard let a = valueA, let b = valueB else {
            return ("--", .neutral)
        }
        
        let diff = a - b
        
        if field.isWattageField {
            let rounded = Int(round(diff))
            let sign = rounded > 0 ? "+" : ""
            if abs(b) >= 1.0 {
                let pct = (diff / b) * 100.0
                let pctSign = pct > 0.04 ? "+" : ""
                let sev = powerSeverity(absPercent: abs(pct), absWatts: abs(diff))
                return ("\(sign)\(rounded)W (\(pctSign)\(String(format: "%.1f", pct))%)", sev)
            } else {
                return ("\(sign)\(rounded)W", abs(diff) <= 2.0 ? .good : .caution)
            }
        }
        
        if field.isHR {
            let rounded = Int(round(diff))
            let sign = rounded > 0 ? "+" : ""
            return ("\(sign)\(rounded)", hrSeverity(absDelta: abs(diff)))
        }
        
        if field.isCadence {
            let rounded = Int(round(diff))
            let sign = rounded > 0 ? "+" : ""
            return ("\(sign)\(rounded)", cadenceSeverity(absDelta: abs(diff)))
        }
        
        switch field {
        case .dfaAlpha1, .intensityFactor, .wattsPerKg, .slWkg, .homeWkg, .slIF, .homeIF, .lapIF, .lapSlIF, .lapHomeIF, .lapSlWkg, .lapHomeWkg:
            let sign = diff > 0.004 ? "+" : ""
            return ("\(sign)\(String(format: "%.2f", diff))", .neutral)
        case .tss, .slTSS, .homeTSS, .lapTSS, .lapSlTSS, .lapHomeTSS:
            let sign = diff > 0.04 ? "+" : ""
            return ("\(sign)\(String(format: "%.1f", diff))", .neutral)
        case .speed, .avgSpeed, .lapSpeed, .lapAvgSpeed, .lapMaxSpeed:
            let factor = unitSystem == .imperial ? 2.236936 : 3.6
            let scaled = diff * factor
            let sign = scaled > 0.04 ? "+" : ""
            return ("\(sign)\(String(format: "%.1f", scaled))", .neutral)
        case .distance, .lapDistance:
            let divisor = unitSystem == .imperial ? 1609.344 : 1000.0
            let scaled = diff / divisor
            let sign = scaled > 0.004 ? "+" : ""
            return ("\(sign)\(String(format: "%.2f", scaled))", .neutral)
        default:
            let rounded = Int(round(diff))
            let sign = rounded > 0 ? "+" : ""
            return ("\(sign)\(rounded)", .neutral)
        }
    }
    
    /// Formats a compact per-lap power delta badge for LapsHistoryView.
    public static func lapPowerDeltaBadge(avgPowerA: Double?, avgPowerB: Double?) -> (text: String, severity: DeltaSeverity)? {
        guard let a = avgPowerA, let b = avgPowerB else { return nil }
        let diff = a - b
        let rounded = Int(round(diff))
        let sign = rounded > 0 ? "+" : ""
        if abs(b) >= 1.0 {
            let pct = (diff / b) * 100.0
            let pctSign = pct > 0.04 ? "+" : ""
            let sev = powerSeverity(absPercent: abs(pct), absWatts: abs(diff))
            return ("Δ \(sign)\(rounded)W (\(pctSign)\(String(format: "%.1f", pct))%)", sev)
        }
        return ("Δ \(sign)\(rounded)W", abs(diff) <= 2.0 ? .good : .caution)
    }
    
    // MARK: - Private Helpers
    
    private static func powerBadge(id: String, label: String, valueA: Double?, valueB: Double?) -> ComparisonBadgeItem {
        guard let a = valueA, let b = valueB else {
            return ComparisonBadgeItem(id: id, label: label, primaryText: "--", secondaryText: "", severity: .neutral)
        }
        let diff = a - b
        let rounded = Int(round(diff))
        let sign = rounded > 0 ? "+" : ""
        if abs(b) >= 1.0 {
            let pct = (diff / b) * 100.0
            let pctSign = pct > 0.04 ? "+" : ""
            return ComparisonBadgeItem(
                id: id,
                label: label,
                primaryText: "\(sign)\(rounded)W",
                secondaryText: "\(pctSign)\(String(format: "%.1f", pct))%",
                severity: powerSeverity(absPercent: abs(pct), absWatts: abs(diff))
            )
        } else {
            return ComparisonBadgeItem(
                id: id,
                label: label,
                primaryText: "\(sign)\(rounded)W",
                secondaryText: "",
                severity: abs(diff) <= 2.0 ? .good : .caution
            )
        }
    }
    
    public static func powerSeverity(absPercent: Double, absWatts: Double) -> DeltaSeverity {
        if absPercent < 2.0 || absWatts <= 2.0 { return .good }
        if absPercent < 5.0 { return .caution }
        return .divergent
    }
    
    public static func hrSeverity(absDelta: Double) -> DeltaSeverity {
        if absDelta < 3.0 { return .good }
        if absDelta < 6.0 { return .caution }
        return .divergent
    }
    
    public static func cadenceSeverity(absDelta: Double) -> DeltaSeverity {
        if absDelta < 2.0 { return .good }
        if absDelta < 5.0 { return .caution }
        return .divergent
    }
}
