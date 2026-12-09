import SwiftUI

struct LapsHistoryView: View {
    @Bindable var workoutManager: WorkoutSessionManager
    let settings: SettingsProvider
    
    private let timeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.timeStyle = .medium
        return df
    }()
    
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Laps History")
                    .font(.headline)
                    .padding(.horizontal)
                
                ForEach(workoutManager.laps.reversed()) { lap in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Lap \(lap.index + 1)")
                                .fontWeight(.bold)
                            
                            Text(lap.type.rawValue.uppercased())
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.secondary.opacity(0.2))
                                .cornerRadius(4)

                            if lap.index == workoutManager.laps.count - 1 {
                                Text("CURRENT")
                                    .font(.caption2.weight(.black))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.green)
                                    .foregroundColor(.white)
                                    .cornerRadius(4)
                            }
                            Spacer()
                        }
                        
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 4) {
                                    Text(timeFormatter.string(from: lap.startTime))
                                    Text("-")
                                    if let end = lap.endTime {
                                        Text(timeFormatter.string(from: end))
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
                        HStack(spacing: 20) {
                            if workoutManager.recorderA.hasAnySensor {
                                LapSummaryColumn(label: "SET A", lap: lap, settings: settings, recorder: workoutManager.recorderA, color: .blue)
                            }
                            
                            if workoutManager.recorderA.hasAnySensor && workoutManager.recorderB.hasAnySensor {
                                Divider()
                            }
                            
                            if workoutManager.recorderB.hasAnySensor {
                                LapSummaryColumn(label: "SET B", lap: lap, settings: settings, recorder: workoutManager.recorderB, color: .purple)
                            }
                        }
                        .padding(10)
                        .background(Color.secondary.opacity(0.05))
                        .cornerRadius(8)
                    }
                    .padding(.horizontal)
                }
            }
            .padding(.vertical)
        }
    }
    
    func formatDuration(_ interval: TimeInterval) -> String {
        let m = Int(interval) / 60
        let s = Int(interval) % 60
        return String(format: "%d:%02d", m, s)
    }
}

struct LapSummaryColumn: View {
    let label: String
    let lap: Lap
    let settings: SettingsProvider
    let recorder: SessionRecorder
    let color: Color
    
    @State private var cachedCompletedMetrics: AggregatedMetrics?
    private static let computationActor = ComputationActor()
    
    private var displayedMetrics: AggregatedMetrics {
        if lap.endTime == nil {
            // Active lap: read O(1) incremental + ComputationActor metrics directly
            return recorder.engine.currentLapMetrics
        }
        return cachedCompletedMetrics ?? AggregatedMetrics()
    }
    
    var body: some View {
        let m = displayedMetrics
        
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 10, weight: .black))
                .foregroundColor(color)
            
            VStack(alignment: .leading, spacing: 2) {
                // Power row
                HStack(spacing: 4) {
                    Image(systemName: "bolt.fill").foregroundColor(.powerAccent)
                    Text(m.standard.avgPower.map { "\(Int(round($0)))" } ?? "--").bold()
                    if let minP = m.standard.minPower, let maxP = m.standard.maxPower {
                        Text("[\(minP)-\(maxP)]").font(.caption2).foregroundColor(.secondary)
                    }
                    if let np = m.standard.normalizedPower {
                        Text("NP: \(Int(round(np)))").font(.caption2).foregroundColor(.orange)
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
        .task(id: lap.endTime) {
            guard let endTime = lap.endTime else { return }
            let points = recorder.trackpoints.filter { point in
                point.time >= lap.startTime && point.time < endTime
            }
            let metricsSettings = settings.metricsSettings
            let computed = await Self.computationActor.calculateLapMetrics(points: points, metricsSettings: metricsSettings)
            guard !Task.isCancelled else { return }
            cachedCompletedMetrics = computed
        }
    }
}
