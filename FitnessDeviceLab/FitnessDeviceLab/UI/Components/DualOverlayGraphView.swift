import SwiftUI
import Charts

/// Metric plotted on the unified Set A vs Set B live overlay graph.
public enum DualOverlayMetric: String, CaseIterable, Identifiable, Sendable {
    case power = "Power"
    case heartRate = "HR"
    case cadence = "Cad"
    
    public var id: String { rawValue }
    
    public var unit: String {
        switch self {
        case .power: return "W"
        case .heartRate: return "bpm"
        case .cadence: return "rpm"
        }
    }
    
    /// Returns the metrics supported by at least one of the two active recorders.
    @MainActor
    public static func availableMetrics(recorderA: SessionRecorder, recorderB: SessionRecorder) -> [DualOverlayMetric] {
        var result: [DualOverlayMetric] = []
        if recorderA.powerSource != nil || recorderB.powerSource != nil {
            result.append(.power)
        }
        if recorderA.hrSource != nil || recorderB.hrSource != nil {
            result.append(.heartRate)
        }
        if recorderA.cadenceSource != nil || recorderB.cadenceSource != nil {
            result.append(.cadence)
        }
        return result.isEmpty ? [.power] : result
    }
    
    /// Extracts the numeric series value for this metric from a trackpoint.
    public func value(from point: Trackpoint) -> Double? {
        switch self {
        case .power: return point.power.map { min(Double($0), 1600) }
        case .heartRate: return point.hr.map(Double.init)
        case .cadence: return point.cadence.map(Double.init)
        }
    }
}

/// Active mode for the single unified graph displayed at the top of the workout dashboard.
enum UnifiedGraphScope: String, Identifiable, Hashable {
    case compare = "Compare"
    case setA = "Set A"
    case setB = "Set B"
    case dfaAlpha1 = "DFA a1"
    
    var id: String { rawValue }
}

/// Renders exactly ONE graph card at the top of the workout dashboard.
/// When two sensor sets are active, defaults to a shared-axis Set A vs Set B overlay
/// instead of duplicating graphs across sensor sets or data pages.
struct UnifiedDashboardGraphCard: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Bindable var viewModel: WorkoutPlayerViewModel
    let settings: any SettingsProvider
    let chartHeight: CGFloat
    
    @State private var dualScope: UnifiedGraphScope = .compare
    @State private var overlayMetric: DualOverlayMetric = .power
    @State private var singleGraphIndex: Int = 0
    
    private var hasA: Bool { viewModel.workoutManager.recorderA.hasAnySensor }
    private var hasB: Bool { viewModel.workoutManager.recorderB.hasAnySensor }
    private var isDual: Bool { hasA && hasB }
    private var profileGraphs: [GraphType] { viewModel.workoutManager.activeProfile.graphs }
    private var includesDFA: Bool { profileGraphs.contains(.dfaAlpha1) }
    
    private var availableScopes: [UnifiedGraphScope] {
        var scopes: [UnifiedGraphScope] = [.compare, .setA, .setB]
        if includesDFA {
            scopes.append(.dfaAlpha1)
        }
        return scopes
    }
    
    private var availableOverlayMetrics: [DualOverlayMetric] {
        DualOverlayMetric.availableMetrics(
            recorderA: viewModel.workoutManager.recorderA,
            recorderB: viewModel.workoutManager.recorderB
        )
    }
    
    var body: some View {
        VStack(spacing: 6) {
            if isDual {
                dualHeaderBar
                dualGraphBody
                    .frame(height: chartHeight)
            } else {
                singleHeaderBar
                singleGraphBody
                    .frame(height: chartHeight)
            }
        }
        .padding(10)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(16)
        .onChange(of: availableOverlayMetrics, initial: true) { _, metrics in
            if !metrics.contains(overlayMetric), let first = metrics.first {
                overlayMetric = first
            }
        }
        .onChange(of: includesDFA, initial: true) { _, hasDFA in
            if !hasDFA && dualScope == .dfaAlpha1 {
                dualScope = .compare
            }
        }
        .onChange(of: profileGraphs.count, initial: true) { _, count in
            if count == 0 {
                singleGraphIndex = 0
            } else if singleGraphIndex >= count {
                singleGraphIndex = count - 1
            }
        }
    }
    
    // MARK: - Dual Sensor Controls & Body
    
    @ViewBuilder
    private var dualHeaderBar: some View {
        HStack(spacing: 6) {
            HStack(spacing: 4) {
                ForEach(availableScopes) { scope in
                    compactPillButton(
                        title: scope.rawValue,
                        isSelected: dualScope == scope,
                        accent: scope == .setA ? .blue : (scope == .setB ? .purple : .accentColor)
                    ) {
                        dualScope = scope
                    }
                }
            }
            .accessibilityIdentifier("dashboard_graph_scope_picker")
            
            Spacer(minLength: 4)
            
            if dualScope == .compare && availableOverlayMetrics.count > 1 {
                HStack(spacing: 3) {
                    ForEach(availableOverlayMetrics) { metric in
                        compactPillButton(
                            title: metric.rawValue,
                            isSelected: overlayMetric == metric,
                            accent: metric == .heartRate ? .red : (metric == .cadence ? .blue : .powerAccent)
                        ) {
                            overlayMetric = metric
                        }
                    }
                }
                .accessibilityIdentifier("dashboard_overlay_metric_picker")
            }
        }
    }
    
    private func compactPillButton(
        title: String,
        isSelected: Bool,
        accent: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption2.weight(.bold))
                .foregroundColor(isSelected ? .white : .secondary)
                .padding(.horizontal, horizontalSizeClass == .compact ? 8 : 10)
                .padding(.vertical, 5)
                .background(isSelected ? accent : Color.secondary.opacity(0.12))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
    
    @ViewBuilder
    private var dualGraphBody: some View {
        switch dualScope {
        case .compare:
            DualOverlayWorkoutGraphView(
                metric: overlayMetric,
                recorderA: viewModel.workoutManager.recorderA,
                chartPointsA: viewModel.chartPointsA,
                labelA: viewModel.deviceNames(recorder: viewModel.workoutManager.recorderA),
                recorderB: viewModel.workoutManager.recorderB,
                chartPointsB: viewModel.chartPointsB,
                labelB: viewModel.deviceNames(recorder: viewModel.workoutManager.recorderB),
                workoutManager: viewModel.workoutManager,
                settings: settings
            )
        case .setA:
            GraphFactoryView(
                type: .workout,
                recorder: viewModel.workoutManager.recorderA,
                chartPoints: viewModel.chartPointsA,
                workoutManager: viewModel.workoutManager,
                settings: settings
            )
        case .setB:
            GraphFactoryView(
                type: .workout,
                recorder: viewModel.workoutManager.recorderB,
                chartPoints: viewModel.chartPointsB,
                workoutManager: viewModel.workoutManager,
                settings: settings
            )
        case .dfaAlpha1:
            DualDFAAlpha1ChartView(
                chartPointsA: viewModel.chartPointsA,
                labelA: viewModel.deviceNames(recorder: viewModel.workoutManager.recorderA),
                chartPointsB: viewModel.chartPointsB,
                labelB: viewModel.deviceNames(recorder: viewModel.workoutManager.recorderB)
            )
        }
    }
    
    // MARK: - Single Sensor Controls & Body
    
    @ViewBuilder
    private var singleHeaderBar: some View {
        if profileGraphs.count > 1 {
            HStack {
                Picker("Graph Type", selection: $singleGraphIndex) {
                    ForEach(0..<profileGraphs.count, id: \.self) { index in
                        Text(profileGraphs[index].title).tag(index)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 220)
                Spacer()
            }
        }
    }
    
    @ViewBuilder
    private var singleGraphBody: some View {
        let activeRecorder = hasA ? viewModel.workoutManager.recorderA : viewModel.workoutManager.recorderB
        let activePoints = hasA ? viewModel.chartPointsA : viewModel.chartPointsB
        let graphType: GraphType = singleGraphIndex < profileGraphs.count ? profileGraphs[singleGraphIndex] : .workout
        
        GraphFactoryView(
            type: graphType,
            recorder: activeRecorder,
            chartPoints: activePoints,
            workoutManager: viewModel.workoutManager,
            settings: settings
        )
    }
}

/// Shared-axis overlay chart plotting Set A (blue) and Set B (purple) together
/// over the workout profile (for structured rides) or growing session timeline (for free rides).
struct DualOverlayWorkoutGraphView: View {
    let metric: DualOverlayMetric
    @Bindable var recorderA: SessionRecorder
    let chartPointsA: [Trackpoint]
    let labelA: String
    @Bindable var recorderB: SessionRecorder
    let chartPointsB: [Trackpoint]
    let labelB: String
    let workoutManager: WorkoutSessionManager
    let settings: any SettingsProvider
    
    var body: some View {
        VStack(spacing: 4) {
            // Color-coded legend showing Set A & Set B
            HStack(spacing: 12) {
                HStack(spacing: 5) {
                    Circle().fill(Color.blue).frame(width: 8, height: 8)
                    Text("Set A")
                        .font(.caption2.weight(.bold))
                        .foregroundColor(.blue)
                }
                HStack(spacing: 5) {
                    Circle().fill(Color.purple).frame(width: 8, height: 8)
                    Text("Set B")
                        .font(.caption2.weight(.bold))
                        .foregroundColor(.purple)
                }
                Spacer(minLength: 4)
                Text(metric.rawValue.uppercased() + " (\(metric.unit))")
                    .font(.caption2.weight(.black))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 4)
            
            GeometryReader { geometry in
                let width = geometry.size.width
                let height = geometry.size.height
                let ftp = max(1.0, workoutManager.effectiveErgFTP)
                let lthr = max(1.0, Double(settings.userLTHR))
                let workout = workoutManager.selectedWorkout
                let scale = workoutManager.workoutDifficultyScale
                
                let referenceStart = workoutManager.sessionStartTime
                    ?? earliestTimestamp(pointsA: chartPointsA, pointsB: chartPointsB)
                    ?? Date()
                
                let totalDuration = computeTotalDuration(
                    workout: workout,
                    referenceStart: referenceStart
                )
                let maxValue = computeSharedMaxValue(
                    workout: workout,
                    ftp: ftp,
                    lthr: lthr,
                    scale: scale
                )
                
                ZStack(alignment: .bottomLeading) {
                    // Horizontal gridlines & labels
                    let axisSteps = yAxisTicks(maxValue: maxValue, ftp: ftp, lthr: lthr)
                    ForEach(axisSteps, id: \.self) { tickVal in
                        if tickVal < maxValue {
                            let y = height * (1.0 - (tickVal / maxValue))
                            Path { path in
                                path.move(to: CGPoint(x: 0, y: y))
                                path.addLine(to: CGPoint(x: width, y: y))
                            }
                            .stroke(Color.secondary.opacity(0.12), style: StrokeStyle(lineWidth: 1, dash: [2]))
                            
                            Text("\(Int(round(tickVal)))")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundColor(.secondary)
                                .position(x: 20, y: max(8, y - 6))
                        }
                    }
                    
                    // Time X-axis labels
                    let timeStep: TimeInterval = totalDuration > 3600 ? 900 : (totalDuration > 1800 ? 600 : 300)
                    ForEach(Array(Swift.stride(from: timeStep, to: totalDuration, by: timeStep)), id: \.self) { t in
                        let x = (CGFloat(t) / CGFloat(totalDuration)) * width
                        Text("\(Int(t / 60))m")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundColor(.secondary.opacity(0.7))
                            .position(x: x, y: height - 6)
                    }
                    
                    // Structured workout target bars in background
                    if let workout {
                        let gapCount = CGFloat(max(0, workout.steps.count - 1))
                        let availableBarWidth = max(1, width - gapCount)
                        HStack(alignment: .bottom, spacing: 1) {
                            ForEach(workout.steps) { step in
                                let stepWidth = max(1, (CGFloat(step.duration) / CGFloat(totalDuration)) * availableBarWidth)
                                let (startVal, endVal) = targetBarHeights(step: step, ftp: ftp, lthr: lthr, scale: scale)
                                RampShape(
                                    startRelativeHeight: min(1.0, startVal / maxValue),
                                    endRelativeHeight: min(1.0, endVal / maxValue)
                                )
                                .fill(stepColor(for: step, scale: scale).opacity(0.18))
                                .frame(width: stepWidth, height: height)
                            }
                        }
                    }
                    
                    // Unified Set A (Blue) & Set B (Purple) overlay lines
                    Chart {
                        ForEach(chartPointsA) { pt in
                            if let yVal = metric.value(from: pt) {
                                let offset = max(0, pt.time.timeIntervalSince(referenceStart))
                                LineMark(
                                    x: .value("Time", offset),
                                    y: .value("Set A", yVal),
                                    series: .value("Series", "Set A")
                                )
                                .foregroundStyle(Color.blue)
                                .lineStyle(StrokeStyle(lineWidth: 2.0))
                            }
                        }
                        
                        ForEach(chartPointsB) { pt in
                            if let yVal = metric.value(from: pt) {
                                let offset = max(0, pt.time.timeIntervalSince(referenceStart))
                                LineMark(
                                    x: .value("Time", offset),
                                    y: .value("Set B", yVal),
                                    series: .value("Series", "Set B")
                                )
                                .foregroundStyle(Color.purple)
                                .lineStyle(StrokeStyle(lineWidth: 2.0))
                            }
                        }
                    }
                    .chartXScale(domain: 0...totalDuration)
                    .chartYScale(domain: 0...maxValue)
                    .chartXAxis(.hidden)
                    .chartYAxis(.hidden)
                    .animation(.none, value: chartPointsA.count + chartPointsB.count)
                    .frame(width: width, height: height)
                    
                    // Playhead for structured workouts
                    if workout != nil {
                        let clampedElapsed = min(totalDuration, max(0, workoutManager.effectiveWorkoutTime))
                        let playheadX = (CGFloat(clampedElapsed) / CGFloat(totalDuration)) * width
                        Rectangle()
                            .fill(Color.primary.opacity(0.8))
                            .frame(width: 2)
                            .offset(x: playheadX)
                    }
                }
            }
        }
    }
    
    // MARK: - Domain Helpers
    
    private func earliestTimestamp(pointsA: [Trackpoint], pointsB: [Trackpoint]) -> Date? {
        switch (pointsA.first?.time, pointsB.first?.time) {
        case let (a?, b?): return min(a, b)
        case let (a?, nil): return a
        case let (nil, b?): return b
        case (nil, nil): return nil
        }
    }
    
    private func computeTotalDuration(workout: StructuredWorkout?, referenceStart: Date) -> TimeInterval {
        if let workout {
            return max(1.0, workout.totalDuration)
        }
        let lastA = recorderA.trackpoints.last?.time ?? referenceStart
        let lastB = recorderB.trackpoints.last?.time ?? referenceStart
        let latest = max(lastA, lastB)
        let duration = max(0, latest.timeIntervalSince(referenceStart))
        return max(300, duration * 1.1)
    }
    
    private func computeSharedMaxValue(workout: StructuredWorkout?, ftp: Double, lthr: Double, scale: Double) -> Double {
        switch metric {
        case .power:
            let maxA = Double(recorderA.engine.calculatedMetrics.standard.maxPower ?? 0)
            let maxB = Double(recorderB.engine.calculatedMetrics.standard.maxPower ?? 0)
            let maxTarget = workout?.steps.map { step in
                let startPct = step.targetPowerPercent ?? 0
                let endPct = step.endTargetPowerPercent ?? startPct
                return max(startPct, endPct) * ftp * scale
            }.max() ?? 0
            return max(1.0, max(maxTarget, max(maxA, maxB), ftp * 1.35) * 1.1)
        case .heartRate:
            let maxA = Double(recorderA.engine.calculatedMetrics.hr.max ?? 0)
            let maxB = Double(recorderB.engine.calculatedMetrics.hr.max ?? 0)
            let maxTarget = workout?.steps.compactMap(\.targetHeartRatePercent).map { $0 * lthr * scale }.max() ?? 0
            return max(1.0, max(maxTarget, max(maxA, maxB), Double(settings.maxHR)) * 1.05)
        case .cadence:
            let maxA = Double(recorderA.engine.calculatedMetrics.cadence.max ?? 0)
            let maxB = Double(recorderB.engine.calculatedMetrics.cadence.max ?? 0)
            return max(120.0, max(maxA, maxB) * 1.1)
        }
    }
    
    private func yAxisTicks(maxValue: Double, ftp: Double, lthr: Double) -> [Double] {
        switch metric {
        case .power:
            return [0.25, 0.5, 0.75, 1.0, 1.25, 1.5].map { $0 * ftp }
        case .heartRate:
            return [0.6, 0.75, 0.9, 1.0, 1.1].map { $0 * lthr }
        case .cadence:
            return [40, 60, 80, 100, 120]
        }
    }
    
    private func targetBarHeights(step: WorkoutStep, ftp: Double, lthr: Double, scale: Double) -> (Double, Double) {
        switch metric {
        case .power:
            let startPct = step.targetPowerPercent ?? 0
            let endPct = step.endTargetPowerPercent ?? startPct
            return (startPct * ftp * scale, endPct * ftp * scale)
        case .heartRate:
            if let hrPct = step.targetHeartRatePercent {
                let hrVal = hrPct * lthr * scale
                return (hrVal, hrVal)
            }
            return (0, 0)
        case .cadence:
            if let cad = step.targetCadence {
                return (Double(cad), Double(cad))
            }
            return (0, 0)
        }
    }
    
    private func stepColor(for step: WorkoutStep, scale: Double) -> Color {
        if let hr = step.targetHeartRatePercent {
            return WorkoutZone.forHRIntensity(hr * scale).color
        }
        let start = step.targetPowerPercent ?? 0
        let end = step.endTargetPowerPercent ?? start
        return WorkoutZone.forIntensity((start + end) / 2.0 * scale).color
    }
}

/// Unified DFA alpha-1 chart overlaying Set A (blue) and Set B (purple) against VT1/VT2 lines.
struct DualDFAAlpha1ChartView: View {
    let chartPointsA: [Trackpoint]
    let labelA: String
    let chartPointsB: [Trackpoint]
    let labelB: String
    
    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 12) {
                HStack(spacing: 5) {
                    Circle().fill(Color.blue).frame(width: 8, height: 8)
                    Text("A: \(labelA)")
                        .font(.caption2.weight(.bold))
                        .lineLimit(1)
                }
                HStack(spacing: 5) {
                    Circle().fill(Color.purple).frame(width: 8, height: 8)
                    Text("B: \(labelB)")
                        .font(.caption2.weight(.bold))
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Text("DFA a1")
                    .font(.caption2.weight(.black))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 4)
            
            Chart {
                RuleMark(y: .value("VT1", 0.75))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 5]))
                    .foregroundStyle(.green.opacity(0.6))
                    .annotation(position: .trailing, alignment: .leading) {
                        Text("VT1 (0.75)")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(.green)
                    }
                
                RuleMark(y: .value("VT2", 0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 5]))
                    .foregroundStyle(.red.opacity(0.6))
                    .annotation(position: .trailing, alignment: .leading) {
                        Text("VT2 (0.50)")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(.red)
                    }
                
                ForEach(chartPointsA) { pt in
                    if let dfa = pt.dfaAlpha1 {
                        LineMark(
                            x: .value("Time", pt.time),
                            y: .value("DFA A", dfa),
                            series: .value("Series", "Set A")
                        )
                        .foregroundStyle(Color.blue)
                        .interpolationMethod(.catmullRom)
                    }
                }
                
                ForEach(chartPointsB) { pt in
                    if let dfa = pt.dfaAlpha1 {
                        LineMark(
                            x: .value("Time", pt.time),
                            y: .value("DFA B", dfa),
                            series: .value("Series", "Set B")
                        )
                        .foregroundStyle(Color.purple)
                        .interpolationMethod(.catmullRom)
                    }
                }
            }
            .chartYScale(domain: 0.3...1.5)
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(position: .leading, values: [0.5, 0.75, 1.0, 1.25]) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let d = value.as(Double.self) {
                            Text(String(format: "%.2f", d))
                                .font(.system(size: 9, design: .monospaced))
                        }
                    }
                }
            }
        }
    }
}
