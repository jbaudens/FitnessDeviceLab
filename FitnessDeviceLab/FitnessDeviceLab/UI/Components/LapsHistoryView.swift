import SwiftUI

struct LapsHistoryView: View {
    @Bindable var workoutManager: WorkoutSessionManager
    let settings: SettingsProvider
    var altitudeReference: AltitudePowerReference = .seaLevel
    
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
        let powerDeltaBadge: (text: String, severity: DeltaSeverity)? = (hasA && hasB)
            ? SensorComparisonCalculator.lapPowerDeltaBadge(
                avgPowerA: metricsA.standard.avgPower,
                avgPowerB: metricsB.standard.avgPower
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
                    Text(badge.text)
                        .font(.system(.caption2, design: .monospaced).weight(.bold))
                        .foregroundColor(badge.severity.color)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(badge.severity.color.opacity(0.12))
                        .cornerRadius(5)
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
    var altitudeReference: AltitudePowerReference = .seaLevel
    
    var body: some View {
        let m = metrics
        let adjAvgPower = altitudeReference == .seaLevel ? m.seaLevel.avgPower : m.home.avgPower
        let showAltitudeAvg: Bool = {
            guard let actual = m.standard.avgPower, let adj = adjAvgPower else { return false }
            return abs(adj - actual) >= 1.0
        }()
        
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.caption2.weight(.black))
                .foregroundColor(color)
            
            VStack(alignment: .leading, spacing: 2) {
                // Power row
                HStack(spacing: 4) {
                    Image(systemName: "bolt.fill").foregroundColor(.powerAccent)
                    Text(m.standard.avgPower.map { "\(Int(round($0)))W" } ?? "--").bold()
                    if showAltitudeAvg, let adj = adjAvgPower {
                        Text("\(altitudeReference.shortLabel) \(Int(round(adj)))W")
                            .font(.caption2.weight(.bold))
                            .foregroundColor(.teal)
                    }
                    if let np = m.standard.normalizedPower {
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
