import SwiftUI
import Charts

struct DualPowerComparisonView: View {
    let recorderA: SessionRecorder
    let recorderB: SessionRecorder
    
    @State private var comparisonPoints: [ComparisonPoint] = []
    @State private var chartComparisonPoints: [ComparisonPoint] = []
    @State private var summary: ComparisonSummary?
    @State private var selectedTab: Int = 0
    @State private var selectedMetric: ComparisonMetric = .power
    @State private var hrComparisonPoints: [HRComparisonPoint] = []
    @State private var timeShiftSeconds: Int = 0
    @State private var csvExportURL: URL? = nil
    @Environment(\.dismiss) private var dismiss
    
    enum ComparisonMetric: String, CaseIterable, Identifiable {
        case power = "Power"
        case heartRate = "Heart Rate"
        var id: String { rawValue }
    }
    
    private var hasDualHRData: Bool {
        recorderA.trackpoints.contains(where: { $0.hr != nil }) &&
        recorderB.trackpoints.contains(where: { $0.hr != nil })
    }
    
    private var setALabel: String {
        selectedMetric == .power
            ? (recorderA.powerSource?.name ?? "Set A")
            : (recorderA.hrSource?.name ?? "Set A")
    }
    
    private var setBLabel: String {
        selectedMetric == .power
            ? (recorderB.powerSource?.name ?? "Set B")
            : (recorderB.hrSource?.name ?? "Set B")
    }
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(spacing: 8) {
                    if hasDualHRData {
                        Picker("Metric", selection: $selectedMetric) {
                            ForEach(ComparisonMetric.allCases) { metric in
                                Text(metric.rawValue).tag(metric)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    
                    if selectedMetric == .power {
                        Picker("Analysis Mode", selection: $selectedTab) {
                            Text("Overview").tag(0)
                            Text("Intervals").tag(1)
                        }
                        .pickerStyle(.segmented)
                    }
                }
                .padding()
                .background(Color.systemBackground)
                
                ScrollView {
                    VStack(spacing: 24) {
                        if selectedMetric == .heartRate {
                            hrOverviewTab
                        } else if let summary {
                            switch selectedTab {
                            case 0:
                                overviewTab(summary: summary)
                            case 1:
                                intervalsTab(summary: summary)
                            default:
                                EmptyView()
                            }
                        } else {
                            ContentUnavailableView("Analyzing...", systemImage: "timer")
                        }
                    }
                    .padding(.vertical)
                }
            }
            .background(Color.systemGroupedBackground)
            .navigationTitle(selectedMetric == .power ? "Dual Power Lab" : "Dual HR Lab")
            .inlineNavigationBarTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if let csvURL = csvExportURL {
                        ShareLink(item: csvURL) {
                            Label("CSV", systemImage: "square.and.arrow.up")
                        }
                        .accessibilityIdentifier("dual_comparison_export_csv_button")
                    }
                }
                ToolbarItem(placement: .adaptiveTrailing) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("dual_comparison_done_button")
                }
            }
            .onAppear {
                generateComparison()
            }
            .onChange(of: timeShiftSeconds) { _, _ in
                generateComparison()
            }
        }
    }
    
    private func generateComparison() {
        let points = PowerComparisonEngine.alignAndCompare(
            pointsA: recorderA.trackpoints,
            pointsB: recorderB.trackpoints,
            timeShiftSeconds: timeShiftSeconds
        )
        self.comparisonPoints = points
        self.chartComparisonPoints = downsampleComparison(points, maxPoints: 400)
        self.summary = PowerComparisonEngine.summarize(points: points)
        self.hrComparisonPoints = buildHRComparisonPoints()
        self.csvExportURL = writeComparisonCSV(points: points)
    }
    
    private func writeComparisonCSV(points: [ComparisonPoint]) -> URL? {
        guard !points.isEmpty else { return nil }
        let csv = PowerComparisonEngine.exportCSV(points: points)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("DualPowerComparison.csv")
        try? Data(csv.utf8).write(to: url, options: .atomic)
        return url
    }
    
    private var timeAlignmentBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("TIME ALIGNMENT (SET B)")
                    .font(.caption2.weight(.black))
                    .foregroundColor(.secondary)
                Text(timeShiftSeconds == 0 ? "No shift (0s)" : String(format: "%+ds shift", timeShiftSeconds))
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
            }
            
            Spacer()
            
            HStack(spacing: 6) {
                Button {
                    timeShiftSeconds = max(-3, timeShiftSeconds - 1)
                } label: {
                    Image(systemName: "minus")
                        .frame(width: 30, height: 28)
                }
                .buttonStyle(.bordered)
                .disabled(timeShiftSeconds <= -3)
                .accessibilityLabel("Shift Set B earlier by 1 second")
                
                Button {
                    timeShiftSeconds = min(3, timeShiftSeconds + 1)
                } label: {
                    Image(systemName: "plus")
                        .frame(width: 30, height: 28)
                }
                .buttonStyle(.bordered)
                .disabled(timeShiftSeconds >= 3)
                .accessibilityLabel("Shift Set B later by 1 second")
                
                Button("Auto-Align") {
                    timeShiftSeconds = PowerComparisonEngine.findOptimalTimeShift(
                        pointsA: recorderA.trackpoints,
                        pointsB: recorderB.trackpoints
                    )
                }
                .font(.caption.weight(.bold))
                .buttonStyle(.borderedProminent)
                .tint(.blue)
                .accessibilityIdentifier("dual_comparison_auto_align_button")
            }
        }
        .padding(12)
        .background(Color.secondarySystemGroupedBackground)
        .cornerRadius(12)
    }
    
    private func downsampleComparison<T>(_ items: [T], maxPoints: Int) -> [T] {
        guard items.count > maxPoints, maxPoints > 2 else { return items }
        let stride = max(1, items.count / maxPoints)
        var result: [T] = []
        result.reserveCapacity(maxPoints + 1)
        for idx in Swift.stride(from: 0, to: items.count, by: stride) {
            result.append(items[idx])
        }
        if let last = items.last, (items.count - 1) % stride != 0 {
            result.append(last)
        }
        return result
    }
    
    private func buildHRComparisonPoints() -> [HRComparisonPoint] {
        let count = min(recorderA.trackpoints.count, recorderB.trackpoints.count)
        guard count > 0 else { return [] }
        let firstTime = recorderA.trackpoints.first?.time ?? Date()
        let raw: [HRComparisonPoint] = (0..<count).compactMap { idx in
            let ptA = recorderA.trackpoints[idx]
            let ptB = recorderB.trackpoints[idx]
            guard ptA.hr != nil || ptB.hr != nil else { return nil }
            return HRComparisonPoint(
                elapsedSeconds: max(0, ptA.time.timeIntervalSince(firstTime)),
                hrA: ptA.hr,
                hrB: ptB.hr
            )
        }
        return downsampleComparison(raw, maxPoints: 400)
    }
    
    private var seriesLegend: some View {
        HStack(spacing: 16) {
            HStack(spacing: 6) {
                Circle().fill(Color.blue).frame(width: 10, height: 10)
                Text("Set A: \(setALabel)")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            HStack(spacing: 6) {
                Circle().fill(Color.purple).frame(width: 10, height: 10)
                Text("Set B: \(setBLabel)")
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            Spacer()
        }
        .padding(.horizontal)
    }
    
    @ViewBuilder
    private var hrOverviewTab: some View {
        let validPairs = hrComparisonPoints.compactMap { pt -> (a: Int, b: Int, delta: Int)? in
            guard let a = pt.hrA, let b = pt.hrB else { return nil }
            return (a, b, a - b)
        }
        let avgA = validPairs.isEmpty ? 0.0 : Double(validPairs.map(\.a).reduce(0, +)) / Double(validPairs.count)
        let avgB = validPairs.isEmpty ? 0.0 : Double(validPairs.map(\.b).reduce(0, +)) / Double(validPairs.count)
        let avgDelta = validPairs.isEmpty ? 0.0 : Double(validPairs.map { abs($0.delta) }.reduce(0, +)) / Double(validPairs.count)
        let maxDelta = validPairs.map { abs($0.delta) }.max() ?? 0
        
        VStack(spacing: 24) {
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    MetricCard(title: "AVG HR A", value: String(format: "%.0f", avgA), unit: "bpm", color: .blue)
                    MetricCard(title: "AVG HR B", value: String(format: "%.0f", avgB), unit: "bpm", color: .purple)
                }
                HStack(spacing: 12) {
                    MetricCard(title: "AVG DELTA", value: String(format: "%.1f", avgDelta), unit: "bpm", color: .orange)
                    MetricCard(title: "MAX DELTA", value: "\(maxDelta)", unit: "bpm", color: .red)
                }
            }
            .padding(.horizontal)
            
            seriesLegend
            
            VStack(alignment: .leading, spacing: 8) {
                Text("HEART RATE OVERLAY")
                    .font(.caption2.weight(.black))
                    .foregroundColor(.secondary)
                    .padding(.horizontal)
                
                Chart {
                    ForEach(hrComparisonPoints) { point in
                        if let hrA = point.hrA {
                            LineMark(x: .value("Time", point.elapsedSeconds), y: .value("HR A", hrA), series: .value("Series", "A"))
                                .foregroundStyle(.blue)
                        }
                        if let hrB = point.hrB {
                            LineMark(x: .value("Time", point.elapsedSeconds), y: .value("HR B", hrB), series: .value("Series", "B"))
                                .foregroundStyle(.purple)
                        }
                    }
                }
                .frame(height: 300)
                .padding()
                .background(Color.secondarySystemGroupedBackground)
                .cornerRadius(12)
                .padding(.horizontal)
            }
        }
    }
    
    @ViewBuilder
    private func overviewTab(summary: ComparisonSummary) -> some View {
        VStack(spacing: 20) {
            timeAlignmentBar
                .padding(.horizontal)
            
            SummaryDashboard(summary: summary)
                .padding(.horizontal)
            
            seriesLegend
            
            VStack(alignment: .leading, spacing: 8) {
                Text("POWER OVERLAY")
                    .font(.caption2.weight(.black))
                    .foregroundColor(.secondary)
                    .padding(.horizontal)
                
                PowerOverlayChart(points: chartComparisonPoints)
                    .frame(height: 360)
                    .padding(.horizontal)
            }
            
            VStack(alignment: .leading, spacing: 8) {
                Text("POWER DELTA (A - B)")
                    .font(.caption2.weight(.black))
                    .foregroundColor(.secondary)
                    .padding(.horizontal)
                
                DeltaChart(points: chartComparisonPoints)
                    .frame(height: 240)
                    .padding(.horizontal)
            }
        }
    }
    
    @ViewBuilder
    private func intervalsTab(summary: ComparisonSummary) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("DETECTED WORK INTERVALS")
                .font(.system(size: 10, weight: .black))
                .foregroundColor(.secondary)
                .padding(.horizontal)
            
            if summary.detectedIntervals.isEmpty {
                ContentUnavailableView("No Intervals Detected", systemImage: "waveform.path.ecg", description: Text("No sustained power efforts were identified."))
            } else {
                ForEach(summary.detectedIntervals) { interval in
                    IntervalRow(interval: interval)
                        .padding(.horizontal)
                }
            }
        }
    }
}

private struct IntervalRow: View {
    let interval: DetectedInterval
    
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(Int(interval.duration))s Interval")
                    .font(.headline)
                Text("Start: \(formatElapsed(interval.startSeconds)) | Target: \(interval.intensity)w")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 4) {
                    Text(String(format: "%+.1f w", interval.delta))
                        .fontWeight(.bold)
                    Text("(\(String(format: "%+.1f%%", interval.percentDelta)))")
                }
                .foregroundColor(abs(interval.percentDelta) < 2 ? .green : (abs(interval.percentDelta) < 5 ? .orange : .red))
                .font(.system(.subheadline, design: .monospaced))
                
                Text("A:\(Int(interval.avgPowerA))w | B:\(Int(interval.avgPowerB))w")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
        .padding()
        .background(Color.secondarySystemGroupedBackground)
        .cornerRadius(12)
    }
    
    private func formatElapsed(_ seconds: TimeInterval) -> String {
        let mins = Int(seconds) / 60
        let secs = Int(seconds) % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}

private struct SummaryDashboard: View {
    let summary: ComparisonSummary
    
    private var biasColor: Color {
        let absPct = abs(summary.meanBiasPercent)
        if absPct < 2.0 { return .green }
        if absPct < 5.0 { return .orange }
        return .red
    }
    
    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                MetricCard(title: "AVG POWER A", value: String(format: "%.0f", summary.avgPowerA), unit: "W", color: .blue)
                MetricCard(title: "AVG POWER B", value: String(format: "%.0f", summary.avgPowerB), unit: "W", color: .purple)
            }
            
            HStack(spacing: 12) {
                MetricCard(
                    title: "MEAN BIAS (A−B)",
                    value: String(format: "%+.1f", summary.meanBias),
                    unit: String(format: "W (%+.1f%%)", summary.meanBiasPercent),
                    color: biasColor
                )
                MetricCard(title: "RMSE / MAE", value: String(format: "%.1f", summary.rmse), unit: String(format: "W (MAE %.1f)", summary.avgDelta), color: .orange)
            }
            
            HStack(spacing: 12) {
                MetricCard(
                    title: "LINEARITY (R²)",
                    value: String(format: "%.3f", summary.rSquared),
                    unit: String(format: "slope %.2f", summary.slope),
                    color: summary.rSquared >= 0.98 ? .green : .orange
                )
                MetricCard(title: "DIVERGENCE (>5%)", value: "\(summary.divergencePoints)", unit: "pts", color: .red)
            }
        }
    }
}

private struct MetricCard: View {
    let title: String
    let value: String
    let unit: String
    let color: Color
    
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 10, weight: .black))
                .foregroundColor(.secondary)
            
            HStack(alignment: .lastTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundColor(color)
                Text(unit)
                    .font(.system(size: 12, weight: .black))
                    .foregroundColor(.secondary)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondarySystemGroupedBackground)
        .cornerRadius(12)
    }
}

private struct PowerOverlayChart: View {
    let points: [ComparisonPoint]
    
    var body: some View {
        Chart {
            ForEach(points) { point in
                if let pA = point.powerA {
                    LineMark(
                        x: .value("Time", point.elapsedSeconds),
                        y: .value("Power A", pA),
                        series: .value("Series", "A")
                    )
                    .foregroundStyle(.blue)
                    .interpolationMethod(.catmullRom)
                }
                
                if let pB = point.powerB {
                    LineMark(
                        x: .value("Time", point.elapsedSeconds),
                        y: .value("Power B", pB),
                        series: .value("Series", "B")
                    )
                    .foregroundStyle(.purple)
                    .interpolationMethod(.catmullRom)
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: 300)) { value in
                AxisGridLine()
                AxisTick()
                if let seconds = value.as(Double.self) {
                    AxisValueLabel {
                        Text(formatElapsed(seconds))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading)
        }
        .padding()
        .background(Color.secondarySystemGroupedBackground)
        .cornerRadius(12)
    }
    
    private func formatElapsed(_ seconds: TimeInterval) -> String {
        let mins = Int(seconds) / 60
        let secs = Int(seconds) % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}

private struct DeltaChart: View {
    let points: [ComparisonPoint]
    
    var body: some View {
        Chart {
            RuleMark(y: .value("Zero", 0))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [5]))
                .foregroundStyle(.secondary)
            
            ForEach(points) { point in
                if let delta = point.delta {
                    AreaMark(
                        x: .value("Time", point.elapsedSeconds),
                        y: .value("Delta", delta)
                    )
                    .foregroundStyle(delta >= 0 ? Color.green.opacity(0.3) : Color.red.opacity(0.3))
                    .interpolationMethod(.linear)
                    
                    LineMark(
                        x: .value("Time", point.elapsedSeconds),
                        y: .value("Delta", delta)
                    )
                    .foregroundStyle(delta >= 0 ? Color.green : Color.red)
                    .interpolationMethod(.linear)
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: 300)) { value in
                AxisGridLine()
                AxisTick()
                if let seconds = value.as(Double.self) {
                    AxisValueLabel {
                        Text(formatElapsed(seconds))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading)
        }
        .padding()
        .background(Color.secondarySystemGroupedBackground)
        .cornerRadius(12)
    }
    
    private func formatElapsed(_ seconds: TimeInterval) -> String {
        let mins = Int(seconds) / 60
        let secs = Int(seconds) % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}

private struct HRComparisonPoint: Identifiable {
    let id = UUID()
    let elapsedSeconds: TimeInterval
    let hrA: Int?
    let hrB: Int?
}

#Preview {
    let settings = SettingsManager()
    let recA = SessionRecorder(settings: settings)
    let recB = SessionRecorder(settings: settings)
    
    let now = Date()
    var pointsA: [Trackpoint] = []
    var pointsB: [Trackpoint] = []
    
    for i in 0..<900 {
        let time = now.addingTimeInterval(TimeInterval(i))
        let progress = Double(i) / 900.0
        
        var basePower: Double = 120.0
        if i > 100 && i < 250 { basePower = 200.0 }
        else if i > 250 && i < 350 { basePower = 100.0 } 
        else if i > 350 && i < 500 { basePower = 350.0 }
        else if i > 500 && i < 600 { basePower = 100.0 } 
        else if i > 600 && i < 750 { basePower = 450.0 }
        else if i > 750 { basePower = 100.0 } 
        
        let pA = basePower * 1.01 + Double.random(in: -2...2)
        pointsA.append(Trackpoint(time: time, power: Int(max(0, pA))))
        
        let drift = progress * -8.0
        let scalingError = (basePower > 300) ? 0.96 : 0.98
        let pB = basePower * scalingError + drift + Double.random(in: -3...3)
        pointsB.append(Trackpoint(time: time, power: Int(max(0, pB))))
    }
    
    recA.trackpoints = pointsA
    recB.trackpoints = pointsB
    
    return DualPowerComparisonView(recorderA: recA, recorderB: recB)
}

#Preview("Comparison Summary Dashboard") {
    let interval = DetectedInterval(
        startSeconds: 300,
        endSeconds: 900,
        duration: 600,
        avgPowerA: 300,
        avgPowerB: 295
    )
    
    let summary = ComparisonSummary(
        avgPowerA: 250,
        avgPowerB: 245,
        maxPowerA: 800,
        maxPowerB: 795,
        avgDelta: 5.0,
        maxDelta: 20,
        totalPoints: 1000,
        divergencePoints: 45,
        detectedIntervals: [interval]
    )
    
    VStack {
        SummaryDashboard(summary: summary)
            .padding()
        
        IntervalRow(interval: summary.detectedIntervals[0])
            .padding()
        
        MetricCard(title: "AVG DELTA", value: "5.0", unit: "w", color: .orange)
            .padding()
    }
    .background(Color.systemGroupedBackground)
}

#Preview("Comparison Charts") {
    let now = Date()
    let points: [ComparisonPoint] = (0..<100).map { i in
        ComparisonPoint(
            timestamp: now.addingTimeInterval(Double(i)),
            elapsedSeconds: Double(i),
            powerA: 200 + Int.random(in: -5...5),
            powerB: 198 + Int.random(in: -5...5)
        )
    }
    
    VStack {
        PowerOverlayChart(points: points)
            .frame(height: 200)
            .padding()
        
        DeltaChart(points: points)
            .frame(height: 200)
            .padding()
    }
}
