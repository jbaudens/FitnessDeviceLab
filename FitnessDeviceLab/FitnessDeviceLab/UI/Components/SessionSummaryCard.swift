import SwiftUI

struct SessionSummaryCard: View {
    let files: [URL]
    let engine: DataFieldEngine
    var durationSeconds: TimeInterval? = nil
    var workKJ: Double? = nil
    var unitSystem: UnitSystem = .metric
    
    var body: some View {
        let m = engine.calculatedMetrics
        let showAltitudeNP: Bool = {
            guard let actual = m.standard.normalizedPower, let sl = m.seaLevel.normalizedPower else { return false }
            return abs(sl - actual) >= 1.0
        }()
        let showAltitudeAvg: Bool = {
            guard let actual = m.standard.avgPower, let sl = m.seaLevel.avgPower else { return false }
            return abs(sl - actual) >= 1.0
        }()
        
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("SESSION SUMMARY")
                    .font(.caption)
                    .fontWeight(.black)
                    .foregroundColor(.green)
                Spacer()
                Image(systemName: "checkmark.seal.fill")
                    .foregroundColor(.green)
            }
            
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 12) {
                if durationSeconds != nil || m.speed.distance != nil || workKJ != nil {
                    GridRow {
                        SummaryMetric(label: "DURATION", value: durationSeconds.map(formatDuration) ?? "--")
                        SummaryMetric(
                            label: "DISTANCE",
                            value: m.speed.distance.map { "\(DataFieldType.distance.format($0, unitSystem: unitSystem)) \(DataFieldType.distance.unit(for: unitSystem))" } ?? "--"
                        )
                    }
                }
                
                GridRow {
                    SummaryMetric(
                        label: "AVG POWER",
                        value: m.standard.avgPower.map { "\(Int(round($0)))W" } ?? "--",
                        subtitle: showAltitudeAvg ? m.seaLevel.avgPower.map { "SL \(Int(round($0)))W" } : nil,
                        subtitleColor: .teal
                    )
                    SummaryMetric(
                        label: "NP®",
                        value: m.standard.normalizedPower.map { "\(Int(round($0)))W" } ?? "--",
                        subtitle: showAltitudeNP ? m.seaLevel.normalizedPower.map { "SL \(Int(round($0)))W" } : nil,
                        subtitleColor: .teal
                    )
                }
                
                GridRow {
                    SummaryMetric(label: "IF®", value: m.standard.intensityFactor.map { String(format: "%.2f", $0) } ?? "--")
                    SummaryMetric(label: "TSS®", value: m.standard.tss.map { "\(Int(round($0)))" } ?? "--")
                }
                
                GridRow {
                    SummaryMetric(label: "AVG HR", value: m.hr.avg.map { "\(Int(round($0))) BPM" } ?? "--")
                    SummaryMetric(label: "MAX HR", value: m.hr.max.map { "\($0) BPM" } ?? "--")
                }
                
                if let kJ = workKJ {
                    GridRow {
                        SummaryMetric(label: "WORK", value: "\(Int(round(kJ))) kJ")
                        Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    }
                }
            }
            
            ShareLink(items: files) {
                Label("Export Session (.TCX & .FIT)", systemImage: "square.and.arrow.up")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding()
            }
            .buttonStyle(.borderedProminent)
            .tint(.green)
        }
        .padding()
        .background(Color.green.opacity(0.05))
        .cornerRadius(16)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.green.opacity(0.2), lineWidth: 1)
        )
    }
    
    private func formatDuration(_ interval: TimeInterval) -> String {
        let total = max(0, Int(round(interval)))
        let hrs = total / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        if hrs > 0 {
            return String(format: "%d:%02d:%02d", hrs, mins, secs)
        }
        return String(format: "%02d:%02d", mins, secs)
    }
}

struct SummaryMetric: View {
    let label: String
    let value: String
    var subtitle: String? = nil
    var subtitleColor: Color = .secondary
    
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2.weight(.black))
                .foregroundColor(.secondary)
            Text(value)
                .font(.system(.headline, design: .monospaced).weight(.bold))
            if let subtitle {
                Text(subtitle)
                    .font(.caption2.weight(.bold))
                    .foregroundColor(subtitleColor)
            }
        }
    }
}
