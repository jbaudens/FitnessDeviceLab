import SwiftUI
import Charts
import Combine

/// Logical grouping of data fields for the Activity Profile editor picker.
public enum DataFieldCategory: String, CaseIterable, Identifiable, Sendable {
    case power = "Power"
    case seaLevelPower = "Altitude (Sea Level)"
    case homePower = "Altitude (Home)"
    case heartRateAndHRV = "Heart Rate & HRV"
    case cadenceAndMotion = "Cadence & Motion"
    case lapMetrics = "Lap Metrics"
    case dualSensorDeltas = "Dual-Set Deltas (A−B)"
    
    public var id: String { rawValue }
    
    public var fields: [DataFieldType] {
        DataFieldType.allCases.filter { $0.category == self }
    }
}

public enum DataFieldType: String, CaseIterable, Identifiable, Codable, Sendable {
    // Heart Rate
    case currentHR = "Heart Rate"
    case avgHR = "Avg HR"
    case maxHR = "Max HR"
    case minHR = "Min HR"
    
    // HRV
    case dfaAlpha1 = "DFA-a1"
    case avnn = "AVNN"
    case sdnn = "SDNN"
    case rmssd = "rMSSD"
    case pnn50 = "pNN50"
    
    // Standard Power
    case currentPower = "Power"
    case power3s = "3s Power"
    case power10s = "10s Power"
    case power30s = "30s Power"
    case avgPower = "Avg Power"
    case maxPower = "Max Power"
    case minPower = "Min Power"
    case normalizedPower = "NP®"
    case intensityFactor = "IF®"
    case tss = "TSS®"
    case wattsPerKg = "Watts/kg"
    case localFTP = "Local FTP"
    case powerBalance = "L/R Bal"
    
    // Sea Level Equivalent
    case slPower = "Sea Level Power"
    case slPower3s = "Sea Level 3s Pwr"
    case slPower10s = "Sea Level 10s Pwr"
    case slPower30s = "Sea Level 30s Pwr"
    case slAvgPower = "Sea Level Avg Pwr"
    case slMaxPower = "Sea Level Max Pwr"
    case slMinPower = "Sea Level Min Pwr"
    case slNP = "Sea Level NP®"
    case slIF = "Sea Level IF®"
    case slTSS = "Sea Level TSS®"
    case slWkg = "Sea Level W/kg"
    case slFTP = "Sea Level FTP"
    
    // Home Equivalent
    case homePower = "Home Power"
    case homePower3s = "Home 3s Pwr"
    case homePower10s = "Home 10s Pwr"
    case homePower30s = "Home 30s Pwr"
    case homeAvgPower = "Home Avg Pwr"
    case homeMaxPower = "Home Max Pwr"
    case homeMinPower = "Home Min Pwr"
    case homeNP = "Home NP®"
    case homeIF = "Home IF®"
    case homeTSS = "Home TSS®"
    case homeWkg = "Home W/kg"
    case homeFTP = "Home FTP"
    
    // Cadence
    case cadence = "Cadence"
    case avgCadence = "Avg Cad"
    case maxCadence = "Max Cad"
    case minCadence = "Min Cad"
    
    // Motion & Environment
    case speed = "Speed"
    case avgSpeed = "Avg Speed"
    case distance = "Distance"
    case altitude = "Altitude"
    
    // Lap Metrics
    case lapAvgPower = "Lap Avg Pwr"
    case lapMaxPower = "Lap Max Pwr"
    case lapMinPower = "Lap Min Pwr"
    case lapNP = "Lap NP®"
    case lapIF = "Lap IF®"
    case lapTSS = "Lap TSS®"
    case lapAvgHR = "Lap Avg HR"
    case lapMaxHR = "Lap Max HR"
    case lapMinHR = "Lap Min HR"
    case lapAvgCadence = "Lap Avg Cad"
    case lapMaxCadence = "Lap Max Cad"
    case lapMinCadence = "Lap Min Cad"
    case lapTime = "Lap Time"
    case lapSpeed = "Lap Speed"
    case lapAvgSpeed = "Lap Avg Speed"
    case lapMaxSpeed = "Lap Max Speed"
    case lapDistance = "Lap Dist"
    
    // Lap Sea Level
    case lapSlAvgPower = "Lap Sea Level Avg Pwr"
    case lapSlMaxPower = "Lap Sea Level Max Pwr"
    case lapSlMinPower = "Lap Sea Level Min Pwr"
    case lapSlNP = "Lap Sea Level NP®"
    case lapSlIF = "Lap Sea Level IF®"
    case lapSlTSS = "Lap Sea Level TSS®"
    case lapSlWkg = "Lap Sea Level W/kg"
    
    // Lap Home
    case lapHomeAvgPower = "Lap Home Avg Pwr"
    case lapHomeMaxPower = "Lap Home Max Pwr"
    case lapHomeMinPower = "Lap Home Min Pwr"
    case lapHomeNP = "Lap Home NP®"
    case lapHomeIF = "Lap Home IF®"
    case lapHomeTSS = "Lap Home TSS®"
    case lapHomeWkg = "Lap Home W/kg"
    
    // Derived Dual-Set Average Deltas (Set A − Set B, shown only when 2 sets share the modality)
    case rideAvgPowerDelta = "Avg Power Δ"
    case rideNPDelta = "NP® Δ"
    case rideAvgHRDelta = "Avg HR Δ"
    case rideAvgCadenceDelta = "Avg Cad Δ"
    case lapAvgPowerDelta = "Lap Avg Pwr Δ"
    case lapNPDelta = "Lap NP® Δ"
    case lapAvgHRDelta = "Lap Avg HR Δ"
    case lapAvgCadenceDelta = "Lap Avg Cad Δ"
    
    public var id: String { rawValue }
    
    /// Category used when organizing fields in the Activity Profile editor.
    public var category: DataFieldCategory {
        switch self {
        case .currentPower, .power3s, .power10s, .power30s, .avgPower, .maxPower, .minPower,
             .normalizedPower, .intensityFactor, .tss, .wattsPerKg, .localFTP, .powerBalance:
            return .power
        case .slPower, .slPower3s, .slPower10s, .slPower30s, .slAvgPower, .slMaxPower, .slMinPower,
             .slNP, .slIF, .slTSS, .slWkg, .slFTP:
            return .seaLevelPower
        case .homePower, .homePower3s, .homePower10s, .homePower30s, .homeAvgPower, .homeMaxPower, .homeMinPower,
             .homeNP, .homeIF, .homeTSS, .homeWkg, .homeFTP:
            return .homePower
        case .currentHR, .avgHR, .maxHR, .minHR, .dfaAlpha1, .avnn, .sdnn, .rmssd, .pnn50:
            return .heartRateAndHRV
        case .cadence, .avgCadence, .maxCadence, .minCadence, .speed, .avgSpeed, .distance, .altitude:
            return .cadenceAndMotion
        case .lapAvgPower, .lapMaxPower, .lapMinPower, .lapNP, .lapIF, .lapTSS,
             .lapAvgHR, .lapMaxHR, .lapMinHR, .lapAvgCadence, .lapMaxCadence, .lapMinCadence,
             .lapTime, .lapSpeed, .lapAvgSpeed, .lapMaxSpeed, .lapDistance,
             .lapSlAvgPower, .lapSlMaxPower, .lapSlMinPower, .lapSlNP, .lapSlIF, .lapSlTSS, .lapSlWkg,
             .lapHomeAvgPower, .lapHomeMaxPower, .lapHomeMinPower, .lapHomeNP, .lapHomeIF, .lapHomeTSS, .lapHomeWkg:
            return .lapMetrics
        case .rideAvgPowerDelta, .rideNPDelta, .rideAvgHRDelta, .rideAvgCadenceDelta,
             .lapAvgPowerDelta, .lapNPDelta, .lapAvgHRDelta, .lapAvgCadenceDelta:
            return .dualSensorDeltas
        }
    }
    
    /// True for derived Set A − Set B average comparison metrics.
    public var isDualSensorDelta: Bool {
        category == .dualSensorDeltas
    }
    
    /// True for current-lap scoped metrics (including derived lap deltas).
    public var isLapMetric: Bool {
        category == .lapMetrics || [
            .lapAvgPowerDelta, .lapNPDelta, .lapAvgHRDelta, .lapAvgCadenceDelta
        ].contains(self)
    }
    
    /// True for live / instantaneous telemetry well-suited for the permanently pinned bar.
    public var isLiveMetric: Bool {
        switch self {
        case .currentHR, .currentPower, .power3s, .power10s, .power30s, .wattsPerKg, .powerBalance,
             .slPower, .slPower3s, .slPower10s, .slPower30s, .slWkg,
             .homePower, .homePower3s, .homePower10s, .homePower30s, .homeWkg,
             .cadence, .speed, .altitude, .dfaAlpha1:
            return true
        default:
            return false
        }
    }
    
    /// Maps a derived dual-set delta field to the underlying per-recorder metric it compares.
    public var underlyingDeltaField: DataFieldType? {
        switch self {
        case .rideAvgPowerDelta: return .avgPower
        case .rideNPDelta: return .normalizedPower
        case .rideAvgHRDelta: return .avgHR
        case .rideAvgCadenceDelta: return .avgCadence
        case .lapAvgPowerDelta: return .lapAvgPower
        case .lapNPDelta: return .lapNP
        case .lapAvgHRDelta: return .lapAvgHR
        case .lapAvgCadenceDelta: return .lapAvgCadence
        default: return nil
        }
    }
    
    /// Returns true if this metric should be visible given the active sensor sets.
    /// Derived dual-set delta metrics are shown only when both Set A and Set B provide the required sensor modality.
    @MainActor
    public func isAvailable(recorderA: SessionRecorder, recorderB: SessionRecorder) -> Bool {
        switch self {
        case .rideAvgPowerDelta, .rideNPDelta, .lapAvgPowerDelta, .lapNPDelta:
            return recorderA.powerSource != nil && recorderB.powerSource != nil
        case .rideAvgHRDelta, .lapAvgHRDelta:
            return recorderA.hrSource != nil && recorderB.hrSource != nil
        case .rideAvgCadenceDelta, .lapAvgCadenceDelta:
            return recorderA.cadenceSource != nil && recorderB.cadenceSource != nil
        default:
            return true
        }
    }
    
    /// Computes formatted display value, unit, and severity color for a derived dual-set delta metric.
    @MainActor
    public func dualDeltaDisplay(
        recorderA: SessionRecorder,
        recorderB: SessionRecorder,
        settings: SettingsProvider,
        altitudeReference: AltitudePowerReference = .current
    ) -> (value: String, unit: String, color: Color)? {
        guard let rawBaseField = underlyingDeltaField else { return nil }
        let baseField = rawBaseField.resolved(for: altitudeReference)
        let valA = baseField.value(for: recorderA.engine, settings: settings)
        let valB = baseField.value(for: recorderB.engine, settings: settings)
        let delta = SensorComparisonCalculator.fieldDelta(
            field: baseField,
            valueA: valA,
            valueB: valB,
            unitSystem: settings.unitSystem
        )
        let unitText: String
        if baseField.isWattageField {
            unitText = "" // Wattage delta already includes W and % (e.g. "+4W (+1.6%)")
        } else {
            unitText = baseField.unit(for: settings.unitSystem)
        }
        let tint: Color = delta.severity == .neutral ? .secondary : delta.severity.color
        return (delta.text, unitText, tint)
    }
    
    var isHR: Bool {
        switch self {
        case .currentHR, .avgHR, .maxHR, .minHR, .lapAvgHR, .lapMaxHR, .lapMinHR: return true
        default: return false
        }
    }
    
    /// True for power fields expressed in Watts (actual or altitude-adjusted).
    var isWattageField: Bool {
        unit(for: .metric) == "W"
    }
    
    /// True for cadence fields expressed in RPM.
    var isCadence: Bool {
        switch self {
        case .cadence, .avgCadence, .maxCadence, .minCadence, .lapAvgCadence, .lapMaxCadence, .lapMinCadence: return true
        default: return false
        }
    }
    
    /// True for Sea Level or Home altitude-adjusted power metrics.
    var isAltitudeAdjusted: Bool {
        switch self {
        case .slPower, .slPower3s, .slPower10s, .slPower30s, .slAvgPower, .slMaxPower, .slMinPower, .slNP, .slIF, .slTSS, .slWkg, .slFTP,
             .homePower, .homePower3s, .homePower10s, .homePower30s, .homeAvgPower, .homeMaxPower, .homeMinPower, .homeNP, .homeIF, .homeTSS, .homeWkg, .homeFTP,
             .lapSlAvgPower, .lapSlMaxPower, .lapSlMinPower, .lapSlNP, .lapSlIF, .lapSlTSS, .lapSlWkg,
             .lapHomeAvgPower, .lapHomeMaxPower, .lapHomeMinPower, .lapHomeNP, .lapHomeIF, .lapHomeTSS, .lapHomeWkg:
            return true
        default:
            return false
        }
    }
    
    /// True for environment/profile baseline metrics that are identical across Set A and Set B.
    var isSharedEnvironmentField: Bool {
        switch self {
        case .altitude, .localFTP, .slFTP, .homeFTP, .lapTime:
            return true
        default:
            return false
        }
    }
    
    /// Maps standard power metrics to the active altitude reference (`Current`, `Home`, or `Sea Level`).
    /// Explicit Sea Level (`sl*`) and Home (`home*`) fields stay fixed so riders can still place them side-by-side if desired.
    public func resolved(for reference: AltitudePowerReference) -> DataFieldType {
        switch reference {
        case .current:
            return self
        case .seaLevel:
            switch self {
            case .currentPower: return .slPower
            case .power3s: return .slPower3s
            case .power10s: return .slPower10s
            case .power30s: return .slPower30s
            case .avgPower: return .slAvgPower
            case .maxPower: return .slMaxPower
            case .minPower: return .slMinPower
            case .normalizedPower: return .slNP
            case .intensityFactor: return .slIF
            case .tss: return .slTSS
            case .wattsPerKg: return .slWkg
            case .localFTP: return .slFTP
            case .lapAvgPower: return .lapSlAvgPower
            case .lapMaxPower: return .lapSlMaxPower
            case .lapMinPower: return .lapSlMinPower
            case .lapNP: return .lapSlNP
            case .lapIF: return .lapSlIF
            case .lapTSS: return .lapSlTSS
            default: return self
            }
        case .home:
            switch self {
            case .currentPower: return .homePower
            case .power3s: return .homePower3s
            case .power10s: return .homePower10s
            case .power30s: return .homePower30s
            case .avgPower: return .homeAvgPower
            case .maxPower: return .homeMaxPower
            case .minPower: return .homeMinPower
            case .normalizedPower: return .homeNP
            case .intensityFactor: return .homeIF
            case .tss: return .homeTSS
            case .wattsPerKg: return .homeWkg
            case .localFTP: return .homeFTP
            case .lapAvgPower: return .lapHomeAvgPower
            case .lapMaxPower: return .lapHomeMaxPower
            case .lapMinPower: return .lapHomeMinPower
            case .lapNP: return .lapHomeNP
            case .lapIF: return .lapHomeIF
            case .lapTSS: return .lapHomeTSS
            default: return self
            }
        }
    }
    
    /// Concise display label tailored for glanceable tiles and side-by-side comparison rows.
    public var compactLabel: String {
        switch self {
        case .slPower: return "SL Power"
        case .slPower3s: return "SL 3s Pwr"
        case .slPower10s: return "SL 10s Pwr"
        case .slPower30s: return "SL 30s Pwr"
        case .slAvgPower: return "SL Avg Pwr"
        case .slMaxPower: return "SL Max Pwr"
        case .slMinPower: return "SL Min Pwr"
        case .slNP: return "SL NP®"
        case .slIF: return "SL IF®"
        case .slTSS: return "SL TSS®"
        case .slWkg: return "SL W/kg"
        case .slFTP: return "SL FTP"
        case .lapSlAvgPower: return "Lap SL Avg"
        case .lapSlMaxPower: return "Lap SL Max"
        case .lapSlMinPower: return "Lap SL Min"
        case .lapSlNP: return "Lap SL NP®"
        case .lapSlIF: return "Lap SL IF®"
        case .lapSlTSS: return "Lap SL TSS®"
        case .lapSlWkg: return "Lap SL W/kg"
        case .lapHomeAvgPower: return "Lap Home Avg"
        case .lapHomeMaxPower: return "Lap Home Max"
        case .lapHomeMinPower: return "Lap Home Min"
        case .lapHomeNP: return "Lap Home NP®"
        case .lapHomeIF: return "Lap Home IF®"
        case .lapHomeTSS: return "Lap Home TSS®"
        case .lapHomeWkg: return "Lap Home W/kg"
        default: return rawValue
        }
    }
    
    func value(for engine: DataFieldEngine, settings: SettingsProvider) -> Double? {
        let m = engine.calculatedMetrics
        let hrv = engine.hrvMetrics
        
        switch self {
        case .currentHR: return engine.currentHR.map { Double($0) }
        case .avgHR: return m.hr.avg
        case .maxHR: return m.hr.max.map { Double($0) }
        case .minHR: return m.hr.min.map { Double($0) }
        case .dfaAlpha1: return hrv.dfaAlpha1
        case .avnn: return hrv.avnn
        case .sdnn: return hrv.sdnn
        case .rmssd: return hrv.rmssd
        case .pnn50: return hrv.pnn50
        
        case .currentPower: return engine.liveStandard.instant.map { Double($0) }
        case .power3s: return engine.liveStandard.power3s.map { Double($0) }
        case .power10s: return engine.liveStandard.power10s.map { Double($0) }
        case .power30s: return engine.liveStandard.power30s.map { Double($0) }
        case .avgPower: return m.standard.avgPower
        case .maxPower: return m.standard.maxPower.map { Double($0) }
        case .minPower: return m.standard.minPower.map { Double($0) }
        case .normalizedPower: return m.standard.normalizedPower
        case .intensityFactor: return m.standard.intensityFactor
        case .tss: return m.standard.tss
        case .wattsPerKg: return engine.liveStandard.wattsPerKg
        case .localFTP: return engine.localFTP
        case .powerBalance: return engine.powerBalance
        
        case .slPower: return engine.liveSeaLevel.instant.map { Double($0) }
        case .slPower3s: return engine.liveSeaLevel.power3s.map { Double($0) }
        case .slPower10s: return engine.liveSeaLevel.power10s.map { Double($0) }
        case .slPower30s: return engine.liveSeaLevel.power30s.map { Double($0) }
        case .slAvgPower: return m.seaLevel.avgPower
        case .slMaxPower: return m.seaLevel.maxPower.map { Double($0) }
        case .slMinPower: return m.seaLevel.minPower.map { Double($0) }
        case .slNP: return m.seaLevel.normalizedPower
        case .slIF: return m.seaLevel.intensityFactor
        case .slTSS: return m.seaLevel.tss
        case .slWkg: return engine.liveSeaLevel.wattsPerKg
        case .slFTP: return engine.slFTP
        
        case .homePower: return engine.liveHome.instant.map { Double($0) }
        case .homePower3s: return engine.liveHome.power3s.map { Double($0) }
        case .homePower10s: return engine.liveHome.power10s.map { Double($0) }
        case .homePower30s: return engine.liveHome.power30s.map { Double($0) }
        case .homeAvgPower: return m.home.avgPower
        case .homeMaxPower: return m.home.maxPower.map { Double($0) }
        case .homeMinPower: return m.home.minPower.map { Double($0) }
        case .homeNP: return m.home.normalizedPower
        case .homeIF: return m.home.intensityFactor
        case .homeTSS: return m.home.tss
        case .homeWkg: return engine.liveHome.wattsPerKg
        case .homeFTP: return settings.userFTP
        
        case .cadence: return engine.currentCadence.map { Double($0) }
        case .avgCadence: return m.cadence.avg
        case .maxCadence: return m.cadence.max.map { Double($0) }
        case .minCadence: return m.cadence.min.map { Double($0) }
        
        case .altitude: return engine.currentAltitude
        case .speed: return engine.currentSpeed
        case .avgSpeed: return m.speed.avg
        case .distance: return m.speed.distance
        
        case .lapAvgPower: return engine.currentLapMetrics.standard.avgPower
        case .lapMaxPower: return engine.currentLapMetrics.standard.maxPower.map { Double($0) }
        case .lapMinPower: return engine.currentLapMetrics.standard.minPower.map { Double($0) }
        case .lapNP: return engine.currentLapMetrics.standard.normalizedPower
        case .lapIF: return engine.currentLapMetrics.standard.intensityFactor
        case .lapTSS: return engine.currentLapMetrics.standard.tss
        case .lapAvgHR: return engine.currentLapMetrics.hr.avg
        case .lapMaxHR: return engine.currentLapMetrics.hr.max.map { Double($0) }
        case .lapMinHR: return engine.currentLapMetrics.hr.min.map { Double($0) }
        case .lapAvgCadence: return engine.currentLapMetrics.cadence.avg
        case .lapMaxCadence: return engine.currentLapMetrics.cadence.max.map { Double($0) }
        case .lapMinCadence: return engine.currentLapMetrics.cadence.min.map { Double($0) }
        case .lapAvgSpeed, .lapSpeed: return engine.currentLapMetrics.speed.avg
        case .lapMaxSpeed: return engine.currentLapMetrics.speed.max
        case .lapDistance: return engine.currentLapMetrics.speed.distance
        case .lapTime:
            return engine.currentLapDuration
            
        case .lapSlAvgPower: return engine.currentLapMetrics.seaLevel.avgPower
        case .lapSlMaxPower: return engine.currentLapMetrics.seaLevel.maxPower.map { Double($0) }
        case .lapSlMinPower: return engine.currentLapMetrics.seaLevel.minPower.map { Double($0) }
        case .lapSlNP: return engine.currentLapMetrics.seaLevel.normalizedPower
        case .lapSlIF: return engine.currentLapMetrics.seaLevel.intensityFactor
        case .lapSlTSS: return engine.currentLapMetrics.seaLevel.tss
        case .lapSlWkg:
            guard settings.userWeight > 0 else { return nil }
            return engine.currentLapMetrics.seaLevel.avgPower.map { $0 / settings.userWeight }
            
        case .lapHomeAvgPower: return engine.currentLapMetrics.home.avgPower
        case .lapHomeMaxPower: return engine.currentLapMetrics.home.maxPower.map { Double($0) }
        case .lapHomeMinPower: return engine.currentLapMetrics.home.minPower.map { Double($0) }
        case .lapHomeNP: return engine.currentLapMetrics.home.normalizedPower
        case .lapHomeIF: return engine.currentLapMetrics.home.intensityFactor
        case .lapHomeTSS: return engine.currentLapMetrics.home.tss
        case .lapHomeWkg:
            guard settings.userWeight > 0 else { return nil }
            return engine.currentLapMetrics.home.avgPower.map { $0 / settings.userWeight }
        case .rideAvgPowerDelta, .rideNPDelta, .rideAvgHRDelta, .rideAvgCadenceDelta,
             .lapAvgPowerDelta, .lapNPDelta, .lapAvgHRDelta, .lapAvgCadenceDelta:
            return nil
        }
    }
    
    var unit: String {
        unit(for: .metric)
    }
    
    func unit(for unitSystem: UnitSystem) -> String {
        switch self {
        case .currentHR, .avgHR, .maxHR, .minHR, .lapAvgHR, .lapMaxHR, .lapMinHR, .rideAvgHRDelta, .lapAvgHRDelta: return "bpm"
        case .dfaAlpha1: return "idx"
        case .avnn, .sdnn, .rmssd: return "ms"
        case .pnn50: return "%"
        case .currentPower, .power3s, .power10s, .power30s, .avgPower, .maxPower, .minPower, .normalizedPower, .localFTP, .slPower, .slPower3s, .slPower10s, .slPower30s, .slAvgPower, .slMaxPower, .slMinPower, .slNP, .slFTP, .homePower, .homePower3s, .homePower10s, .homePower30s, .homeAvgPower, .homeMaxPower, .homeMinPower, .homeNP, .homeFTP, .lapAvgPower, .lapMaxPower, .lapMinPower, .lapNP, .lapSlAvgPower, .lapSlMaxPower, .lapSlMinPower, .lapSlNP, .lapHomeAvgPower, .lapHomeMaxPower, .lapHomeMinPower, .lapHomeNP: return "W"
        case .rideAvgPowerDelta, .rideNPDelta, .lapAvgPowerDelta, .lapNPDelta: return ""
        case .intensityFactor, .slIF, .homeIF, .lapIF, .lapSlIF, .lapHomeIF: return "IF"
        case .tss, .slTSS, .homeTSS, .lapTSS, .lapSlTSS, .lapHomeTSS: return "TSS"
        case .cadence, .avgCadence, .maxCadence, .minCadence, .lapAvgCadence, .lapMaxCadence, .lapMinCadence, .rideAvgCadenceDelta, .lapAvgCadenceDelta: return "rpm"
        case .powerBalance: return "%L"
        case .altitude: return unitSystem == .imperial ? "ft" : "m"
        case .speed, .avgSpeed, .lapSpeed, .lapAvgSpeed, .lapMaxSpeed: return unitSystem == .imperial ? "mph" : "km/h"
        case .distance, .lapDistance: return unitSystem == .imperial ? "mi" : "km"
        case .lapTime: return ""
        case .wattsPerKg, .slWkg, .homeWkg, .lapSlWkg, .lapHomeWkg: return "W/kg"
        }
    }
    
    var color: Color {
        switch self {
        case .currentHR, .avgHR, .maxHR, .minHR, .lapAvgHR, .lapMaxHR, .lapMinHR, .rideAvgHRDelta, .lapAvgHRDelta: return .red
        case .dfaAlpha1, .avnn, .sdnn, .rmssd, .pnn50: return .purple
        case .slPower, .slPower3s, .slPower10s, .slPower30s, .slAvgPower, .slMaxPower, .slMinPower, .slNP, .slWkg, .slFTP,
             .homePower, .homePower3s, .homePower10s, .homePower30s, .homeAvgPower, .homeMaxPower, .homeMinPower, .homeNP, .homeWkg, .homeFTP,
             .lapSlAvgPower, .lapSlMaxPower, .lapSlMinPower, .lapSlNP, .lapSlWkg,
             .lapHomeAvgPower, .lapHomeMaxPower, .lapHomeMinPower, .lapHomeNP, .lapHomeWkg:
            return .teal
        case .intensityFactor, .tss, .slIF, .slTSS, .homeIF, .homeTSS, .lapNP, .lapIF, .lapTSS, .lapSlIF, .lapSlTSS, .lapHomeIF, .lapHomeTSS: return .orange
        case .cadence, .avgCadence, .maxCadence, .minCadence, .lapAvgCadence, .lapMaxCadence, .lapMinCadence, .rideAvgCadenceDelta, .lapAvgCadenceDelta: return .blue
        case .speed, .avgSpeed, .lapSpeed, .lapAvgSpeed, .lapMaxSpeed, .distance, .lapDistance: return .green
        case .powerBalance: return .orange
        case .altitude: return .green
        case .lapTime: return .secondary
        case .rideAvgPowerDelta, .rideNPDelta, .lapAvgPowerDelta, .lapNPDelta: return .indigo
        default: return .powerAccent
        }
    }
    
    func format(_ value: Double, unitSystem: UnitSystem = .metric) -> String {
        switch self {
        case .dfaAlpha1, .intensityFactor, .wattsPerKg, .slWkg, .homeWkg, .slIF, .homeIF, .lapIF, .lapSlIF, .lapHomeIF, .lapSlWkg, .lapHomeWkg:
            return String(format: "%.2f", value)
        case .tss, .slTSS, .homeTSS, .lapTSS, .lapSlTSS, .lapHomeTSS:
            return String(format: "%.1f", value)
        case .speed, .avgSpeed, .lapSpeed, .lapAvgSpeed, .lapMaxSpeed:
            let factor = unitSystem == .imperial ? 2.236936 : 3.6
            return String(format: "%.1f", value * factor)
        case .distance, .lapDistance:
            let divisor = unitSystem == .imperial ? 1609.344 : 1000.0
            return String(format: "%.2f", value / divisor)
        case .altitude:
            let displayVal = unitSystem == .imperial ? value * 3.28084 : value
            return String(format: "%.0f", displayVal)
        case .lapTime:
            let m = Int(value) / 60
            let s = Int(value) % 60
            return String(format: "%d:%02d", m, s)
        default:
            return String(format: "%.0f", value)
        }
    }
}

// MARK: - Components

struct DataFieldGrid: View {
    var engine: DataFieldEngine
    let fields: [DataFieldType]
    let settings: SettingsProvider
    var recorderA: SessionRecorder? = nil
    var recorderB: SessionRecorder? = nil
    var altitudeReference: AltitudePowerReference = .current
    var isWide: Bool = false
    var isEditing: Bool = false
    var onRemove: ((DataFieldType) -> Void)? = nil
    var onMoveLeft: ((DataFieldType) -> Void)? = nil
    var onMoveRight: ((DataFieldType) -> Void)? = nil
    var onPinToBar: ((DataFieldType) -> Void)? = nil
    
    var body: some View {
        let minWidth: CGFloat = isWide ? 148 : 108
        let maxWidth: CGFloat = isWide ? 220 : 170
        let cols = [
            GridItem(.adaptive(minimum: minWidth, maximum: maxWidth), spacing: isWide ? 10 : 8)
        ]
        
        LazyVGrid(columns: cols, alignment: .leading, spacing: isWide ? 10 : 8) {
            ForEach(Array(fields.enumerated()), id: \.element.id) { index, field in
                let tile = DataFieldTile(
                    type: field,
                    engine: engine,
                    settings: settings,
                    recorderA: recorderA,
                    recorderB: recorderB,
                    altitudeReference: altitudeReference,
                    isWide: isWide
                )
                
                tile
                    .overlay(alignment: .topTrailing) {
                        if isEditing, let onRemove {
                            HStack(spacing: 4) {
                                if index > 0, let onMoveLeft {
                                    Button {
                                        onMoveLeft(field)
                                    } label: {
                                        Image(systemName: "chevron.left")
                                            .font(.caption2.weight(.bold))
                                            .frame(width: 24, height: 24)
                                            .background(Color.systemBackground.opacity(0.95))
                                            .clipShape(Circle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Move \(field.rawValue) earlier")
                                }
                                if index < fields.count - 1, let onMoveRight {
                                    Button {
                                        onMoveRight(field)
                                    } label: {
                                        Image(systemName: "chevron.right")
                                            .font(.caption2.weight(.bold))
                                            .frame(width: 24, height: 24)
                                            .background(Color.systemBackground.opacity(0.95))
                                            .clipShape(Circle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Move \(field.rawValue) later")
                                }
                                Button(role: .destructive) {
                                    onRemove(field)
                                } label: {
                                    Image(systemName: "minus.circle.fill")
                                        .font(.callout)
                                        .foregroundColor(.red)
                                        .frame(width: 26, height: 26)
                                        .background(Color.systemBackground.opacity(0.95))
                                        .clipShape(Circle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Remove \(field.rawValue)")
                            }
                            .padding(4)
                        }
                    }
                    .contextMenu {
                        if let onPinToBar, !field.isDualSensorDelta {
                            Button {
                                onPinToBar(field)
                            } label: {
                                Label("Pin to Top Bar", systemImage: "pin.fill")
                            }
                        }
                        if index > 0, let onMoveLeft {
                            Button {
                                onMoveLeft(field)
                            } label: {
                                Label("Move Earlier", systemImage: "arrow.left")
                            }
                        }
                        if index < fields.count - 1, let onMoveRight {
                            Button {
                                onMoveRight(field)
                            } label: {
                                Label("Move Later", systemImage: "arrow.right")
                            }
                        }
                        if let onRemove {
                            Button(role: .destructive) {
                                onRemove(field)
                            } label: {
                                Label("Remove Metric", systemImage: "trash")
                            }
                        }
                    }
            }
        }
    }
}

/// A value-stable view for displaying a single data field metric.
/// This view depends only on stable value types (String, Color) to optimize
/// SwiftUI redraws by avoiding direct dependencies on large observable engines.
struct DataFieldDisplayView: View {
    let label: String
    let value: String
    let unit: String
    let color: Color
    var isWide: Bool = false
    
    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: 4) {
            VStack(alignment: .leading, spacing: isWide ? 4 : 2) {
                Text(label)
                    .font(.caption2.weight(.bold))
                    .foregroundColor(.secondary)
                    .textCase(.uppercase)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                
                HStack(alignment: .lastTextBaseline, spacing: 3) {
                    Text(value)
                        .font(.system(isWide ? .title2 : .title3, design: .rounded).weight(.bold))
                        .monospacedDigit()
                        .foregroundColor(color)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                    
                    if !unit.isEmpty {
                        Text(unit)
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, isWide ? 10 : 8)
        .padding(.horizontal, isWide ? 12 : 10)
        .background(color.opacity(0.08))
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(color.opacity(0.18), lineWidth: 0.75)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
        .accessibilityValue(unit.isEmpty ? value : "\(value) \(unit)")
    }
}

struct DataFieldTile: View {
    let type: DataFieldType
    var engine: DataFieldEngine
    let settings: SettingsProvider
    var recorderA: SessionRecorder? = nil
    var recorderB: SessionRecorder? = nil
    var altitudeReference: AltitudePowerReference = .current
    var isWide: Bool = false
    
    var body: some View {
        if type.isDualSensorDelta,
           let recA = recorderA,
           let recB = recorderB,
           let delta = type.dualDeltaDisplay(
               recorderA: recA,
               recorderB: recB,
               settings: settings,
               altitudeReference: altitudeReference
           ) {
            DataFieldDisplayView(
                label: type.compactLabel,
                value: delta.value,
                unit: delta.unit,
                color: delta.color,
                isWide: isWide
            )
        } else {
            DataFieldDisplayView(
                label: type.compactLabel,
                value: valueText,
                unit: type.unit(for: settings.unitSystem),
                color: type.color,
                isWide: isWide
            )
        }
    }
    
    private var valueText: String {
        guard let val = type.value(for: engine, settings: settings) else { return "--" }
        return type.format(val, unitSystem: settings.unitSystem)
    }
}

#Preview("Data Field Tiles") {
    let settings = SettingsManager()
    let engine = DataFieldEngine(settings: settings)
    let _ = {
        engine.currentHR = 150
        engine.currentCadence = 90
        engine.liveStandard.instant = 250
        return true
    }()
    
    ScrollView {
        VStack(spacing: 20) {
            DataFieldTile(type: .currentPower, engine: engine, settings: settings)
            DataFieldTile(type: .currentHR, engine: engine, settings: settings)
            DataFieldTile(type: .cadence, engine: engine, settings: settings)
            DataFieldTile(type: .normalizedPower, engine: engine, settings: settings)
            
            DataFieldGrid(
                engine: engine,
                fields: [.currentPower, .avgPower, .currentHR, .avgHR, .cadence, .avgCadence],
                settings: settings
            )
            .padding()
        }
        .padding()
    }
}
