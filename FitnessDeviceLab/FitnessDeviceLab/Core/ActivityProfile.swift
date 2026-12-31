import SwiftUI

public enum GraphType: Codable, Identifiable, Hashable, Sendable {
    case workout
    case dfaAlpha1
    case metric(DataFieldType)
    
    public var id: String {
        switch self {
        case .workout: return "workout"
        case .dfaAlpha1: return "dfaAlpha1"
        case .metric(let field): return "metric-\(field.rawValue)"
        }
    }
    
    public var title: String {
        switch self {
        case .workout: return "WORKOUT"
        case .dfaAlpha1: return "DFA a1"
        case .metric(let field): return field.rawValue.uppercased()
        }
    }
}

public struct ActivityProfile: Identifiable, Codable, Hashable, Sendable {
    public var id = UUID()
    public var name: String
    public var iconName: String
    public var colorName: String
    public var pinnedMetrics: [DataFieldType]
    public var rideAnalyticsFields: [DataFieldType]
    public var lapAnalyticsFields: [DataFieldType]
    public var pages: [DataPage]
    public var graphs: [GraphType]
    
    /// Curated color options available in the Activity Profile editor.
    public static let colorPalette: [String] = ["blue", "purple", "green", "orange", "red", "teal", "pink"]
    
    /// Curated SF Symbol icon options available in the Activity Profile editor.
    public static let iconOptions: [String] = [
        "bicycle",
        "waveform.path.ecg",
        "bolt.fill",
        "flame.fill",
        "heart.fill",
        "mountain.2.fill",
        "gauge.with.needle",
        "timer"
    ]
    
    public static let defaultProfileID = UUID(uuid: (
        0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x41, 0x11,
        0x81, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x01
    ))
    
    public static let dfaAnalysisProfileID = UUID(uuid: (
        0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x41, 0x11,
        0x81, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x02
    ))
    
    /// Default permanently visible live metrics bar (HR, 3s Power, Current Speed, Cadence).
    public static let defaultPinnedMetrics: [DataFieldType] = [
        .power3s, .currentHR, .speed, .cadence
    ]
    
    /// Default session-wide ride analytics and averages (power fields automatically adapt to Current / Home / Sea Level;
    /// derived A−B deltas auto-hide on single-set rides).
    public static let defaultRideAnalyticsFields: [DataFieldType] = [
        .avgPower, .normalizedPower, .intensityFactor, .tss,
        .avgHR, .maxHR, .avgSpeed, .distance, .wattsPerKg,
        .avgCadence, .powerBalance, .localFTP,
        .rideAvgPowerDelta, .rideNPDelta, .rideAvgHRDelta, .rideAvgCadenceDelta
    ]
    
    /// Default current-lap analytics and averages (power fields automatically adapt to Current / Home / Sea Level;
    /// derived A−B deltas auto-hide on single-set rides).
    public static let defaultLapAnalyticsFields: [DataFieldType] = [
        .lapAvgPower, .lapNP, .lapIF, .lapTSS,
        .lapAvgHR, .lapMaxHR, .lapAvgCadence, .lapAvgSpeed, .lapDistance, .lapTime,
        .lapAvgPowerDelta, .lapNPDelta, .lapAvgHRDelta, .lapAvgCadenceDelta
    ]
    
    public init(
        id: UUID = UUID(),
        name: String,
        iconName: String,
        colorName: String,
        pinnedMetrics: [DataFieldType] = ActivityProfile.defaultPinnedMetrics,
        rideAnalyticsFields: [DataFieldType] = ActivityProfile.defaultRideAnalyticsFields,
        lapAnalyticsFields: [DataFieldType] = ActivityProfile.defaultLapAnalyticsFields,
        pages: [DataPage] = [],
        graphs: [GraphType]
    ) {
        self.id = id
        self.name = name
        self.iconName = iconName
        self.colorName = colorName
        self.pinnedMetrics = pinnedMetrics
        self.rideAnalyticsFields = rideAnalyticsFields
        self.lapAnalyticsFields = lapAnalyticsFields
        self.pages = pages
        self.graphs = graphs
    }
    
    enum CodingKeys: String, CodingKey {
        case id, name, iconName, colorName
        case pinnedMetrics, rideAnalyticsFields, lapAnalyticsFields
        case pages, graphs
    }
    
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.name = try container.decode(String.self, forKey: .name)
        self.iconName = try container.decode(String.self, forKey: .iconName)
        self.colorName = try container.decode(String.self, forKey: .colorName)
        self.pages = try container.decodeIfPresent([DataPage].self, forKey: .pages) ?? []
        self.graphs = try container.decodeIfPresent([GraphType].self, forKey: .graphs) ?? [.workout]
        self.pinnedMetrics = try container.decodeIfPresent([DataFieldType].self, forKey: .pinnedMetrics)
            ?? ActivityProfile.defaultPinnedMetrics
        self.rideAnalyticsFields = try container.decodeIfPresent([DataFieldType].self, forKey: .rideAnalyticsFields)
            ?? ActivityProfile.defaultRideAnalyticsFields
        self.lapAnalyticsFields = try container.decodeIfPresent([DataFieldType].self, forKey: .lapAnalyticsFields)
            ?? ActivityProfile.defaultLapAnalyticsFields
    }
    
    public static func color(for name: String) -> Color {
        switch name.lowercased() {
        case "blue": return .blue
        case "purple": return .purple
        case "green": return .green
        case "orange": return .orange
        case "red": return .red
        case "teal": return .teal
        case "pink": return .pink
        default: return .blue
        }
    }
    
    public var color: Color {
        Self.color(for: colorName)
    }
    
    public static let defaultProfile = ActivityProfile(
        id: defaultProfileID,
        name: "Cycling",
        iconName: "bicycle",
        colorName: "blue",
        pinnedMetrics: defaultPinnedMetrics,
        rideAnalyticsFields: defaultRideAnalyticsFields,
        lapAnalyticsFields: defaultLapAnalyticsFields,
        pages: [
            // Page 1: Pacing & Altitude — live actual + altitude-adjusted power, interval pacing, and session load
            DataPage(title: "Pacing & Altitude", fields: [
                .power3s, .slPower3s, .currentHR, .cadence,
                .lapAvgPower, .lapSlAvgPower, .lapAvgHR, .avgPower,
                .normalizedPower, .slNP, .intensityFactor, .tss
            ]),
            // Page 2: Deep Analysis — rolling power, efficiency, L/R balance, altitude baseline, HRV, and motion
            DataPage(title: "Deep Analysis", fields: [
                .power10s, .power30s, .wattsPerKg, .slWkg,
                .powerBalance, .lapNP, .lapSlNP, .lapAvgCadence,
                .slAvgPower, .localFTP, .slFTP, .altitude,
                .dfaAlpha1, .avgHR, .speed, .distance
            ])
        ],
        graphs: [.workout]
    )
    
    public static let dfaAnalysisProfile = ActivityProfile(
        id: dfaAnalysisProfileID,
        name: "DFA Analysis",
        iconName: "waveform.path.ecg",
        colorName: "purple",
        pinnedMetrics: [.dfaAlpha1, .power3s, .currentHR, .speed],
        rideAnalyticsFields: [
            .avgPower, .normalizedPower, .intensityFactor, .tss,
            .avgHR, .maxHR, .rmssd, .sdnn, .avnn, .pnn50,
            .avgSpeed, .distance, .localFTP,
            .rideAvgPowerDelta, .rideAvgHRDelta
        ],
        lapAnalyticsFields: [
            .lapAvgPower, .lapNP, .lapAvgHR, .lapMaxHR,
            .lapAvgCadence, .lapAvgSpeed, .lapDistance, .lapTime,
            .lapAvgPowerDelta, .lapAvgHRDelta
        ],
        pages: [
            DataPage(title: "DFA & Pacing", fields: [
                .dfaAlpha1, .currentHR, .power3s, .slPower3s,
                .lapAvgPower, .lapSlAvgPower, .lapAvgHR, .avgHR,
                .avgPower, .rmssd, .sdnn, .lapTime
            ]),
            DataPage(title: "HRV & Altitude", fields: [
                .avnn, .pnn50, .maxHR, .normalizedPower,
                .slNP, .intensityFactor, .tss, .localFTP,
                .slFTP, .altitude, .cadence, .distance
            ])
        ],
        graphs: [.workout, .dfaAlpha1]
    )
    
    public static let availableProfiles: [ActivityProfile] = [
        .defaultProfile,
        .dfaAnalysisProfile
    ]
    
    /*public static let defaultProfile = ActivityProfile(
        name: "Cycling",
        pages: [
            // Page 1: General
            DataPage(fields: [
                .currentPower, .power3s, .powerBalance, .currentHR, .cadence,
                .speed, .distance, .normalizedPower, .avgPower
            ]),
            
            // Page 2: Lap Metrics
            DataPage(fields: [
                .lapAvgPower, .lapNP, .lapAvgHR, .lapCadence,
                .lapSpeed, .lapDistance, .lapTime, .intensityFactor, .tss
            ]),
            
            // Page 3: Power Focus
            DataPage(fields: [
                .currentPower, .power3s,
                .power10s, .power30s,
                .avgPower, .maxPower,
                .normalizedPower, .intensityFactor,
                .tss, .wattsPerKg,
                .localFTP
            ]),
            
            // Page 4: Home Equivalents (Normalized to ftpAltitude)
            DataPage(fields: [
                .homePower, .homePower3s,
                .homePower10s, .homePower30s,
                .homeAvgPower, .homeMaxPower,
                .homeNP, .homeIF, 
                .homeTSS, .homeWkg, 
                .homeFTP
            ]),
            
            // Page 4: Sea Level Equivalents (Normalized to 0m)
            DataPage(fields: [
                .slPower, .slPower3s,
                .slPower10s, .slPower30s,
                .slAvgPower, .slMaxPower,
                .slNP, .slIF, 
                .slTSS, .slWkg, 
                .slFTP
            ]),
            
            // Page 5: HR & HRV Focus
            DataPage(fields: [
                .currentHR, .avgHR,
                .maxHR, .dfaAlpha1,
                .rmssd, .sdnn,
                .avnn, .pnn50
            ]),
        ]
    )*/
}

public struct DataPage: Identifiable, Codable, Hashable, Sendable {
    public var id = UUID()
    public var title: String
    public var fields: [DataFieldType]
    
    public init(id: UUID = UUID(), title: String = "", fields: [DataFieldType]) {
        self.id = id
        self.title = title
        self.fields = fields
    }
    
    enum CodingKeys: String, CodingKey {
        case id, title, fields
    }
    
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        self.fields = try container.decode([DataFieldType].self, forKey: .fields)
    }
}
