import SwiftUI

struct LapsHistoryView: View {
    @Bindable var workoutManager: WorkoutSessionManager
    let settings: SettingsProvider
    var altitudeReference: AltitudePowerReference = .current
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Laps History")
                    .font(.headline)
                    .padding(.horizontal)
                
                if workoutManager.laps.isEmpty {
                    Text("Laps will appear here once recording starts.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .padding(.horizontal)
                } else {
                    ForEach(workoutManager.laps.reversed()) { lap in
                        LapRowCard(
                            lap: lap,
                            isCurrent: lap.index == workoutManager.laps.count - 1,
                            workoutManager: workoutManager,
                            settings: settings,
                            altitudeReference: altitudeReference
                        )
                        .padding(.horizontal)
                    }
                }
            }
            .padding(.vertical)
        }
    }
}

private struct LapRowCard: View {
    let lap: Lap
    let isCurrent: Bool
    @Bindable var workoutManager: WorkoutSessionManager
    let settings: SettingsProvider
    let altitudeReference: AltitudePowerReference
    
    @State private var cachedMetricsA: AggregatedMetrics?
    @State private var cachedMetricsB: AggregatedMetrics?
    private static let computationActor = ComputationActor()
    
    private static let timeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.timeStyle = .medium
        return df
    }()
    
    private var hasA: Bool { workoutManager.recorderA.hasAnySensor }
    private var hasB: Bool { workoutManager.recorderB.hasAnySensor }
    
    private var metricsA: AggregatedMetrics {
        if lap.endTime == nil {
            return workoutManager.recorderA.engine.currentLapMetrics
        }
        return cachedMetricsA ?? AggregatedMetrics()
    }
    
    private var metricsB: AggregatedMetrics {
        if lap.endTime == nil {
            return workoutManager.recorderB.engine.currentLapMetrics
        }
        return cachedMetricsB ?? AggregatedMetrics()
    }
    
    var body: some View {
        let showPowerDelta = workoutManager.recorderA.powerSource != nil && workoutManager.recorderB.powerSource != nil
        let showHRDelta = workoutManager.recorderA.hrSource != nil && workoutManager.recorderB.hrSource != nil
        let showCadDelta = workoutManager.recorderA.cadenceSource != nil && workoutManager.recorderB.cadenceSource != nil
        
        let displayAvgA: Double? = {
            switch altitudeReference {
            case .current: return metricsA.standard.avgPower
            case .home: return metricsA.home.avgPower
            case .seaLevel: return metricsA.seaLevel.avgPower
            }
        }()
        let displayAvgB: Double? = {
            switch altitudeReference {
            case .current: return metricsB.standard.avgPower
            case .home: return metricsB.home.avgPower
            case .seaLevel: return metricsB.seaLevel.avgPower
            }
        }()
        
        let powerDeltaBadge: (text: String, severity: DeltaSeverity)? = showPowerDelta
            ? SensorComparisonCalculator.lapPowerDeltaBadge(
                avgPowerA: displayAvgA,
                avgPowerB: displayAvgB
            )
            : nil
        let hrDeltaBadge: (text: String, severity: DeltaSeverity)? = showHRDelta
            ? SensorComparisonCalculator.lapHRDeltaBadge(
                avgHRA: metricsA.hr.avg,
                avgHRB: metricsB.hr.avg
            )
            : nil
        let cadDeltaBadge: (text: String, severity: DeltaSeverity)? = showCadDelta
            ? SensorComparisonCalculator.lapCadenceDeltaBadge(
                avgCadA: metricsA.cadence.avg,
                avgCadB: metricsB.cadence.avg
            )
            : nil
        
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("Lap \(lap.index + 1)")
                    .fontWeight(.bold)
                
                Text(lap.type.rawValue.uppercased())
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.2))
                    .cornerRadius(4)
                
                if isCurrent {
                    Text("CURRENT")
                        .font(.caption2.weight(.black))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.green)
                        .foregroundColor(.white)
                        .cornerRadius(4)
                }
                
                Spacer(minLength: 4)
                
                if let badge = powerDeltaBadge {
                    deltaPill(text: badge.text, severity: badge.severity)
                }
            }
            
            if hrDeltaBadge != nil || cadDeltaBadge != nil {
                HStack(spacing: 6) {
                    if let badge = hrDeltaBadge {
                        deltaPill(text: badge.text, severity: badge.severity)
                    }
                    if let badge = cadDeltaBadge {
                        deltaPill(text: badge.text, severity: badge.severity)
                    }
                    Spacer(minLength: 0)
                }
            }
            
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(Self.timeFormatter.string(from: lap.startTime))
                        Text("-")
                        if let end = lap.endTime {
                            Text(Self.timeFormatter.string(from: end))
                        } else {
                            Text("Now")
                        }
                    }
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    
                    Text("Duration: \(formatDuration(lap.duration))")
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                        .foregroundColor(.primary)
                }
                Spacer()
            }
            .monospacedDigit()
            
            // Lap Summary Table (A vs B)
            HStack(spacing: 16) {
                if hasA {
                    LapSummaryColumn(
                        label: "SET A",
                        metrics: metricsA,
                        color: .blue,
                        altitudeReference: altitudeReference
                    )
                }
                
                if hasA && hasB {
                    Divider()
                }
                
                if hasB {
                    LapSummaryColumn(
                        label: "SET B",
                        metrics: metricsB,
                        color: .purple,
                        altitudeReference: altitudeReference
                    )
                }
            }
            .padding(10)
            .background(Color.secondary.opacity(0.05))
            .cornerRadius(8)
        }
        .task(id: lap.endTime) {
            guard let endTime = lap.endTime else { return }
            let metricsSettings = settings.metricsSettings
            if hasA {
                let pointsA = workoutManager.recorderA.trackpoints.filter { $0.time >= lap.startTime && $0.time < endTime }
                cachedMetricsA = await Self.computationActor.calculateLapMetrics(points: pointsA, metricsSettings: metricsSettings)
            }
            if hasB {
                let pointsB = workoutManager.recorderB.trackpoints.filter { $0.time >= lap.startTime && $0.time < endTime }
                cachedMetricsB = await Self.computationActor.calculateLapMetrics(points: pointsB, metricsSettings: metricsSettings)
            }
        }
    }
    
    private func deltaPill(text: String, severity: DeltaSeverity) -> some View {
        Text(text)
            .font(.system(.caption2, design: .monospaced).weight(.bold))
            .foregroundColor(severity.color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(severity.color.opacity(0.12))
            .cornerRadius(5)
    }
    
    private func formatDuration(_ interval: TimeInterval) -> String {
        let m = Int(interval) / 60
        let s = Int(interval) % 60
        return String(format: "%d:%02d", m, s)
    }
}

struct LapSummaryColumn: View {
    let label: String
    let metrics: AggregatedMetrics
    let color: Color
    var altitudeReference: AltitudePowerReference = .current
    
    var body: some View {
        let m = metrics
        let powerBucket: PowerMetrics = {
            switch altitudeReference {
            case .current: return m.standard
            case .home: return m.home
            case .seaLevel: return m.seaLevel
            }
        }()
        let showActualTag: Bool = {
            guard altitudeReference != .current,
                  let actual = m.standard.avgPower,
                  let displayed = powerBucket.avgPower else { return false }
            return abs(displayed - actual) >= 1.0
        }()
        
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.caption2.weight(.black))
                .foregroundColor(color)
            
            VStack(alignment: .leading, spacing: 2) {
                // Power row
                HStack(spacing: 4) {
                    Image(systemName: "bolt.fill")
                        .foregroundColor(altitudeReference == .current ? .powerAccent : .teal)
                    Text(powerBucket.avgPower.map { "\(Int(round($0)))W" } ?? "--").bold()
                    if showActualTag, let actual = m.standard.avgPower {
                        Text("ACT \(Int(round(actual)))W")
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(.secondary)
                    }
                    if let np = powerBucket.normalizedPower {
                        Text("NP \(Int(round(np)))")
                            .font(.caption2)
                            .foregroundColor(.orange)
                    }
                }
                
                // HR row
                HStack(spacing: 4) {
                    Image(systemName: "heart.fill").foregroundColor(.red)
                    Text(m.hr.avg.map { "\(Int(round($0)))" } ?? "--").bold()
                    if let minHR = m.hr.min, let maxHR = m.hr.max {
                        Text("[\(minHR)-\(maxHR)]").font(.caption2).foregroundColor(.secondary)
                    }
                }
                
                // Cadence row
                HStack(spacing: 4) {
                    Image(systemName: "bicycle").foregroundColor(.blue)
                    Text(m.cadence.avg.map { "\(Int(round($0)))" } ?? "--").bold()
                    if let minCad = m.cadence.min, let maxCad = m.cadence.max {
                        Text("[\(minCad)-\(maxCad)]").font(.caption2).foregroundColor(.secondary)
                    }
                }
            }
            .font(.system(size: 12, weight: .medium, design: .rounded))
        }
    }
}
