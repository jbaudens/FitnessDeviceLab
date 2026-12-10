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
        }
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
    
    /// Maps altitude-adjusted fields between Sea Level and Home reference elevations.
    public func resolved(for reference: AltitudePowerReference) -> DataFieldType {
        switch reference {
        case .seaLevel:
            switch self {
            case .homePower: return .slPower
            case .homePower3s: return .slPower3s
            case .homePower10s: return .slPower10s
            case .homePower30s: return .slPower30s
            case .homeAvgPower: return .slAvgPower
            case .homeMaxPower: return .slMaxPower
            case .homeMinPower: return .slMinPower
            case .homeNP: return .slNP
            case .homeIF: return .slIF
            case .homeTSS: return .slTSS
            case .homeWkg: return .slWkg
            case .homeFTP: return .slFTP
            case .lapHomeAvgPower: return .lapSlAvgPower
            case .lapHomeMaxPower: return .lapSlMaxPower
            case .lapHomeMinPower: return .lapSlMinPower
            case .lapHomeNP: return .lapSlNP
            case .lapHomeIF: return .lapSlIF
            case .lapHomeTSS: return .lapSlTSS
            case .lapHomeWkg: return .lapSlWkg
            default: return self
            }
        case .home:
            switch self {
            case .slPower: return .homePower
            case .slPower3s: return .homePower3s
            case .slPower10s: return .homePower10s
            case .slPower30s: return .homePower30s
            case .slAvgPower: return .homeAvgPower
            case .slMaxPower: return .homeMaxPower
            case .slMinPower: return .homeMinPower
            case .slNP: return .homeNP
            case .slIF: return .homeIF
            case .slTSS: return .homeTSS
            case .slWkg: return .homeWkg
            case .slFTP: return .homeFTP
            case .lapSlAvgPower: return .lapHomeAvgPower
            case .lapSlMaxPower: return .lapHomeMaxPower
            case .lapSlMinPower: return .lapHomeMinPower
            case .lapSlNP: return .lapHomeNP
            case .lapSlIF: return .lapHomeIF
            case .lapSlTSS: return .lapHomeTSS
            case .lapSlWkg: return .lapHomeWkg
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
        }
    }
    
    var unit: String {
        unit(for: .metric)
    }
    
    func unit(for unitSystem: UnitSystem) -> String {
        switch self {
        case .currentHR, .avgHR, .maxHR, .minHR, .lapAvgHR, .lapMaxHR, .lapMinHR: return "bpm"
        case .dfaAlpha1: return "idx"
        case .avnn, .sdnn, .rmssd: return "ms"
        case .pnn50: return "%"
        case .currentPower, .power3s, .power10s, .power30s, .avgPower, .maxPower, .minPower, .normalizedPower, .localFTP, .slPower, .slPower3s, .slPower10s, .slPower30s, .slAvgPower, .slMaxPower, .slMinPower, .slNP, .slFTP, .homePower, .homePower3s, .homePower10s, .homePower30s, .homeAvgPower, .homeMaxPower, .homeMinPower, .homeNP, .homeFTP, .lapAvgPower, .lapMaxPower, .lapMinPower, .lapNP, .lapSlAvgPower, .lapSlMaxPower, .lapSlMinPower, .lapSlNP, .lapHomeAvgPower, .lapHomeMaxPower, .lapHomeMinPower, .lapHomeNP: return "W"
        case .intensityFactor, .slIF, .homeIF, .lapIF, .lapSlIF, .lapHomeIF: return "IF"
        case .tss, .slTSS, .homeTSS, .lapTSS, .lapSlTSS, .lapHomeTSS: return "TSS"
        case .cadence, .avgCadence, .maxCadence, .minCadence, .lapAvgCadence, .lapMaxCadence, .lapMinCadence: return "rpm"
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
        case .currentHR, .avgHR, .maxHR, .minHR, .lapAvgHR, .lapMaxHR, .lapMinHR: return .red
        case .dfaAlpha1, .avnn, .sdnn, .rmssd, .pnn50: return .purple
        case .slPower, .slPower3s, .slPower10s, .slPower30s, .slAvgPower, .slMaxPower, .slMinPower, .slNP, .slWkg, .slFTP,
             .homePower, .homePower3s, .homePower10s, .homePower30s, .homeAvgPower, .homeMaxPower, .homeMinPower, .homeNP, .homeWkg, .homeFTP,
             .lapSlAvgPower, .lapSlMaxPower, .lapSlMinPower, .lapSlNP, .lapSlWkg,
             .lapHomeAvgPower, .lapHomeMaxPower, .lapHomeMinPower, .lapHomeNP, .lapHomeWkg:
            return .teal
        case .intensityFactor, .tss, .slIF, .slTSS, .homeIF, .homeTSS, .lapNP, .lapIF, .lapTSS, .lapSlIF, .lapSlTSS, .lapHomeIF, .lapHomeTSS: return .orange
        case .cadence, .avgCadence, .maxCadence, .minCadence, .lapAvgCadence, .lapMaxCadence, .lapMinCadence: return .blue
        case .speed, .avgSpeed, .lapSpeed, .lapAvgSpeed, .lapMaxSpeed, .distance, .lapDistance: return .green
        case .powerBalance: return .orange
        case .altitude: return .green
        case .lapTime: return .secondary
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
    
    var body: some View {
        let cols = [
            GridItem(.adaptive(minimum: 100, maximum: 160), spacing: 8)
        ]
        
        LazyVGrid(columns: cols, alignment: .leading, spacing: 8) {
            ForEach(fields) { field in
                DataFieldTile(type: field, engine: engine, settings: settings)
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
    
    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.caption2.weight(.bold))
                    .foregroundColor(.secondary)
                    .textCase(.uppercase)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                
                HStack(alignment: .lastTextBaseline, spacing: 2) {
                    Text(value)
                        .font(.system(.title3, design: .rounded).weight(.bold))
                        .monospacedDigit()
                        .foregroundColor(color)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    
                    Text(unit)
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .background(color.opacity(0.08))
        .cornerRadius(8)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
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
    
    var body: some View {
        DataFieldDisplayView(
            label: type.compactLabel,
            value: valueText,
            unit: type.unit(for: settings.unitSystem),
            color: type.color
        )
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
