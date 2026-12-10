import SwiftUI
import Charts

struct WorkoutGraphView: View {
    let workout: StructuredWorkout
    let userFTP: Double
    let userLTHR: Double
    var showAxis: Bool = true
    var elapsedTime: TimeInterval? = nil
    var recorder: SessionRecorder? = nil
    var chartPoints: [Trackpoint] = []
    var sessionStartTime: Date? = nil
    var scale: Double = 1.0
    
    init(workout: StructuredWorkout, userFTP: Double, userLTHR: Double, showAxis: Bool = true, elapsedTime: TimeInterval? = nil, recorder: SessionRecorder? = nil, chartPoints: [Trackpoint] = [], sessionStartTime: Date? = nil, scale: Double = 1.0) {
        self.workout = workout
        self.userFTP = userFTP
        self.userLTHR = userLTHR
        self.showAxis = showAxis
        self.elapsedTime = elapsedTime
        self.recorder = recorder
        self.chartPoints = chartPoints
        self.sessionStartTime = sessionStartTime
        self.scale = scale
    }
    
    var body: some View {
        VStack(spacing: 4) {
            if showAxis {
                HStack {
                    Spacer()
                    GraphLegend()
                }
                .padding(.horizontal, 10)
            }
            
            GeometryReader { geometry in
                let width = geometry.size.width
                let height = geometry.size.height
                let totalDuration = max(1.0, workout.totalDuration)
                let ftp = max(1.0, userFTP)
                let lthr = max(1.0, userLTHR)
                let workoutScale = scale
                let isHROnlyWorkout = workout.hasHR && !workout.hasPower
                
                // Calculate max value in absolute units (Watts or BPM)
                let maxTargetValue = workout.steps.map { step in
                    if let hrPct = step.targetHeartRatePercent {
                        return hrPct * lthr * workoutScale
                    } else {
                        let startPct = step.targetPowerPercent ?? 0.0
                        let endPct = step.endTargetPowerPercent ?? startPct
                        return max(startPct, endPct) * ftp * workoutScale
                    }
                }.max() ?? (isHROnlyWorkout ? lthr : ftp)
                
                // PERFORMANCE OPTIMIZATION: Use pre-calculated engine metrics instead of scanning trackpoints
                let maxActualPower = Double(recorder?.engine.calculatedMetrics.standard.maxPower ?? 0)
                let maxActualHR = Double(recorder?.engine.calculatedMetrics.hr.max ?? 0)
                
                // Final domain max (capped power scaling at 1.5 * FTP if no high target exists)
                let maxPossibleBaseline = isHROnlyWorkout ? max(maxActualHR, lthr * 1.15) : max(maxActualPower, ftp * 1.5)
                let maxValue = max(1.0, max(maxTargetValue, min(maxPossibleBaseline, max(maxActualPower, maxActualHR))) * 1.1)
                
                ZStack(alignment: .bottomLeading) {
                    // Background grid lines and labels
                    if showAxis {
                        let axisBase = isHROnlyWorkout ? lthr : ftp
                        let increments: [Double] = isHROnlyWorkout ? [0.6, 0.75, 0.9, 1.0, 1.1] : [0.25, 0.5, 0.75, 1.0, 1.25, 1.5]
                        ForEach(increments, id: \.self) { pct in
                            let axisVal = pct * axisBase
                            if axisVal < maxValue {
                                let y = height * (1.0 - (axisVal / maxValue))
                                
                                // Grid line
                                Path { path in
                                    path.move(to: CGPoint(x: 0, y: y))
                                    path.addLine(to: CGPoint(x: width, y: y))
                                }
                                .stroke(Color.secondary.opacity(0.1), style: StrokeStyle(lineWidth: 1, dash: [2]))
                                
                                // Labels
                                Text("\(Int(round(axisVal)))")
                                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                                    .foregroundColor(.secondary)
                                    .position(x: 20, y: y - 6)
                                
                                Text("\(Int(round(axisVal)))")
                                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                                    .foregroundColor(.secondary)
                                    .position(x: width - 20, y: y - 6)
                            }
                        }
                        
                        // Time X-axis
                        let timeStep: TimeInterval = totalDuration > 3600 ? 900 : (totalDuration > 1800 ? 600 : 300)
                        ForEach(Array(Swift.stride(from: timeStep, to: totalDuration, by: timeStep)), id: \.self) { t in
                            let x = (CGFloat(t) / CGFloat(totalDuration)) * width
                            Text("\(Int(t/60))m")
                                .font(.system(size: 8, weight: .bold, design: .monospaced))
                                .foregroundColor(.secondary.opacity(0.5))
                                .position(x: x, y: height - 6)
                        }
                    }
                    
                    // The target bars (background)
                    let gapCount = CGFloat(max(0, workout.steps.count - 1))
                    let availableBarWidth = max(1, width - gapCount)
                    HStack(alignment: .bottom, spacing: 1) {
                        ForEach(workout.steps) { step in
                            let stepWidth = max(1, (CGFloat(step.duration) / CGFloat(totalDuration)) * availableBarWidth)
                            let (startVal, endVal, avgPercent) = stepDisplayValues(step: step, ftp: ftp, lthr: lthr, scale: workoutScale)
                            
                            RampShape(startRelativeHeight: startVal * workoutScale / maxValue,
                                      endRelativeHeight: endVal * workoutScale / maxValue)
                                .fill(color(for: step, scale: workoutScale).opacity(0.3))
                                .frame(width: stepWidth, height: height)
                                .overlay(alignment: .bottom) {
                                    if stepWidth > 30 {
                                        Text("\(Int(round(avgPercent * 100)))%")
                                            .font(.system(size: 8, weight: .black, design: .monospaced))
                                            .foregroundColor(color(for: step, scale: workoutScale).opacity(0.8))
                                            .padding(.bottom, 2)
                                            .fixedSize()
                                    }
                                }
                        }
                    }
                    
                    // The live data (foreground)
                    if let recorder = recorder {
                        PerformanceChart(
                            recorder: recorder,
                            chartPoints: chartPoints,
                            totalDuration: totalDuration,
                            maxPower: maxValue,
                            startTime: sessionStartTime
                        )
                        .frame(width: width, height: height)
                    }
                    
                    // Playhead
                    if let elapsed = elapsedTime {
                        let playheadX = (CGFloat(elapsed) / CGFloat(totalDuration)) * width
                        Rectangle()
                            .fill(Color.white)
                            .frame(width: 2)
                            .shadow(radius: 2)
                            .offset(x: playheadX)
                    }
                }
            }
        }
    }
    
    private func stepDisplayValues(step: WorkoutStep, ftp: Double, lthr: Double, scale: Double) -> (start: Double, end: Double, avgPercent: Double) {
        if let hrPct = step.targetHeartRatePercent {
            let hrVal = hrPct * lthr
            return (hrVal, hrVal, hrPct * scale)
        }
        let startPct = step.targetPowerPercent ?? 0.0
        let endPct = step.endTargetPowerPercent ?? startPct
        return (startPct * ftp, endPct * ftp, ((startPct + endPct) / 2.0) * scale)
    }
    
    private func color(for step: WorkoutStep, scale: Double) -> Color {
        if let hr = step.targetHeartRatePercent {
            return WorkoutZone.forHRIntensity(hr * scale).color
        }
        let start = step.targetPowerPercent ?? 0
        let end = step.endTargetPowerPercent ?? start
        return WorkoutZone.forIntensity((start + end) / 2.0 * scale).color
    }
}

struct RampShape: Shape {
    let startRelativeHeight: Double
    let endRelativeHeight: Double
    
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let h = rect.height
        let w = rect.width
        
        path.move(to: CGPoint(x: 0, y: h))
        path.addLine(to: CGPoint(x: 0, y: h * (1.0 - startRelativeHeight)))
        path.addLine(to: CGPoint(x: w, y: h * (1.0 - endRelativeHeight)))
        path.addLine(to: CGPoint(x: w, y: h))
        path.closeSubpath()
        
        return path
    }
}

struct SessionGraphView: View {
    @Bindable var recorder: SessionRecorder
    let chartPoints: [Trackpoint]
    let userFTP: Double
    let userLTHR: Double
    var showAxis: Bool = true
    
    var body: some View {
        VStack(spacing: 4) {
            if showAxis {
                HStack {
                    Spacer()
                    GraphLegend()
                }
                .padding(.horizontal, 10)
            }
            
            GeometryReader { geometry in
                let width = geometry.size.width
                let height = geometry.size.height
                
                let firstTime = recorder.trackpoints.first?.time ?? Date()
                let lastTime = recorder.trackpoints.last?.time ?? firstTime
                let duration = lastTime.timeIntervalSince(firstTime)
                let totalDuration = max(300, duration * 1.1)
                let ftp = userFTP

                // PERFORMANCE OPTIMIZATION: Use pre-calculated engine metrics
                let maxActualPower = Double(recorder.engine.calculatedMetrics.standard.maxPower ?? 0)
                let maxActualHR = Double(recorder.engine.calculatedMetrics.hr.max ?? 0)
                
                let maxValue = max(ftp * 1.5, max(maxActualPower, maxActualHR)) * 1.1
                
                ZStack(alignment: .bottomLeading) {
                    if showAxis {
                        let increments: [Double] = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5]
                        ForEach(increments, id: \.self) { pct in
                            let wattVal = pct * ftp
                            if wattVal < maxValue {
                                let y = height * (1.0 - (wattVal / maxValue))
                                
                                Path { path in
                                    path.move(to: CGPoint(x: 0, y: y))
                                    path.addLine(to: CGPoint(x: width, y: y))
                                }
                                .stroke(Color.secondary.opacity(0.1), style: StrokeStyle(lineWidth: 1, dash: [2]))
                                
                                Text("\(Int(wattVal))")
                                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                                    .foregroundColor(.secondary)
                                    .position(x: 20, y: y - 6)
                            }
                        }
                        
                        let timeStep: TimeInterval = totalDuration > 3600 ? 900 : (totalDuration > 1800 ? 600 : 300)
                        ForEach(Array(Swift.stride(from: timeStep, to: totalDuration, by: timeStep)), id: \.self) { t in
                            let x = (CGFloat(t) / CGFloat(totalDuration)) * width
                            Text("\(Int(t/60))m")
                                .font(.system(size: 8, weight: .bold, design: .monospaced))
                                .foregroundColor(.secondary.opacity(0.8))
                                .position(x: x, y: height - 6)
                        }
                    }
                    
                    GrowingPerformanceChart(
                        recorder: recorder,
                        chartPoints: chartPoints,
                        totalDuration: totalDuration,
                        maxPower: maxValue
                    )
                    .frame(width: width, height: height)
                }
            }
        }
    }
}

struct GrowingPerformanceChart: View {
    @Bindable var recorder: SessionRecorder
    let chartPoints: [Trackpoint]
    let totalDuration: TimeInterval
    let maxPower: Double
    
    var body: some View {
        let startTime = chartPoints.first?.time ?? recorder.trackpoints.first?.time
        
        Chart {
            ForEach(chartPoints) { pt in
                let timeOffset = pt.time.timeIntervalSince(startTime ?? pt.time)
                
                if let pwr = pt.power {
                    LineMark(
                        x: .value("Time", timeOffset),
                        y: .value("Power", min(Double(pwr), 1600)),
                        series: .value("Metric", "Power")
                    )
                    .foregroundStyle(Color.powerAccent)
                }
                
                if let cad = pt.cadence {
                    LineMark(
                        x: .value("Time", timeOffset),
                        y: .value("Cadence", Double(cad)),
                        series: .value("Metric", "Cadence")
                    )
                    .foregroundStyle(Color.blue)
                }
                
                if let hr = pt.hr {
                    LineMark(
                        x: .value("Time", timeOffset),
                        y: .value("HR", Double(hr)),
                        series: .value("Metric", "HR")
                    )
                    .foregroundStyle(Color.red)
                }
            }
        }
        .chartXScale(domain: 0...totalDuration)
        .chartYScale(domain: 0...maxPower)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .animation(.none, value: chartPoints.count)
    }
}

struct PerformanceChart: View {
    @Bindable var recorder: SessionRecorder
    let chartPoints: [Trackpoint]
    let totalDuration: TimeInterval
    let maxPower: Double
    let startTime: Date?
    
    var body: some View {
        let referenceStartTime = startTime ?? chartPoints.first?.time
        
        Chart {
            ForEach(chartPoints) { pt in
                let timeOffset = pt.time.timeIntervalSince(referenceStartTime ?? pt.time)
                
                if let pwr = pt.power {
                    LineMark(
                        x: .value("Time", timeOffset),
                        y: .value("Power", min(Double(pwr), 1600)),
                        series: .value("Metric", "Power")
                    )
                    .foregroundStyle(Color.powerAccent)
                }
                
                if let cad = pt.cadence {
                    LineMark(
                        x: .value("Time", timeOffset),
                        y: .value("Cadence", Double(cad)),
                        series: .value("Metric", "Cadence")
                    )
                    .foregroundStyle(Color.blue)
                }
                
                if let hr = pt.hr {
                    LineMark(
                        x: .value("Time", timeOffset),
                        y: .value("HR", Double(hr)),
                        series: .value("Metric", "HR")
                    )
                    .foregroundStyle(Color.red)
                }
            }
        }
        .chartXScale(domain: 0...totalDuration)
        .chartYScale(domain: 0...maxPower)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .animation(.none, value: chartPoints.count)
    }
}

struct WorkoutRowView: View {
    let workout: StructuredWorkout
    let userFTP: Double
    let userLTHR: Double
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(workout.name)
                            .font(.headline)
                        
                        Text("Z\(workout.primaryZone.rawValue)")
                            .font(.system(size: 10, weight: .black))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(workout.primaryZone.color)
                            .foregroundColor(.white)
                            .cornerRadius(4)
                    }
                    
                    HStack(spacing: 6) {
                        Text("\(Int(workout.totalDuration / 60)) min")
                        Text("•")
                        Text("IF \(String(format: "%.2f", workout.intensityFactor))")
                        Text("•")
                        
                        if workout.isHybrid {
                            HStack(spacing: 4) {
                                Image(systemName: "bolt.fill").foregroundColor(.powerAccent)
                                Image(systemName: "heart.fill").foregroundColor(.red)
                                Text("Hybrid")
                            }
                            .imageScale(.small)
                        } else {
                            Label(workout.primaryMetric.rawValue, systemImage: workout.primaryMetric == .power ? "bolt.fill" : "heart.fill")
                                .foregroundColor(workout.primaryMetric == .power ? .powerAccent : .red)
                                .imageScale(.small)
                        }
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            WorkoutGraphView(workout: workout, userFTP: userFTP, userLTHR: userLTHR, showAxis: false, chartPoints: [])
                .frame(height: 50)
        }
        .padding(.vertical, 8)
    }
}

// MARK: - Legend Components

struct DFAAlpha1ChartView: View {
    @Bindable var recorder: SessionRecorder
    let chartPoints: [Trackpoint]
    
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Chart {
                // Threshold lines
                RuleMark(y: .value("VT1", 0.75))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 5]))
                    .foregroundStyle(.green.opacity(0.5))
                    .annotation(position: .trailing, alignment: .leading) {
                        Text("VT1 (0.75)")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundColor(.green)
                    }
                
                RuleMark(y: .value("VT2", 0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 5]))
                    .foregroundStyle(.red.opacity(0.5))
                    .annotation(position: .trailing, alignment: .leading) {
                        Text("VT2 (0.50)")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundColor(.red)
                    }
                
                ForEach(chartPoints) { pt in
                    if let dfa = pt.dfaAlpha1 {
                        LineMark(
                            x: .value("Time", pt.time),
                            y: .value("DFA a1", dfa)
                        )
                        .foregroundStyle(.purple)
                        .interpolationMethod(.catmullRom)
                        
                        AreaMark(
                            x: .value("Time", pt.time),
                            y: .value("DFA a1", dfa)
                        )
                        .foregroundStyle(.purple.opacity(0.1))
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
                                .font(.system(size: 8, design: .monospaced))
                        }
                    }
                }
            }
        }
    }
}

struct GraphLegend: View {
    var body: some View {
        HStack(spacing: 12) {
            LegendItem(label: "Power", icon: "bolt.fill", color: .powerAccent)
            LegendItem(label: "Cadence", icon: "bicycle", color: .blue)
            LegendItem(label: "HR", icon: "heart.fill", color: .red)
        }
        .font(.caption2.weight(.bold))
    }
}

struct LegendItem: View {
    let label: String
    let icon: String
    let color: Color
    
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .foregroundColor(color)
            Text(label.uppercased())
                .foregroundColor(.secondary)
        }
    }
}

#Preview("Session Graph") {
    let recorder = SessionRecorder(settings: SettingsManager())
    
    // Add 1000 points
    let _ = {
        let now = Date()
        for i in 0..<1000 {
            let pt = Trackpoint(
                time: now.addingTimeInterval(Double(i)),
                hr: 120 + Int(sin(Double(i)/20.0) * 10),
                power: 200 + Int(cos(Double(i)/20.0) * 50)
            )
            recorder.trackpoints.append(pt)
        }
        return true
    }()
    
    VStack(alignment: .leading) {
        Text("Free Ride Graph").font(.headline)
        SessionGraphView(recorder: recorder, chartPoints: recorder.trackpoints, userFTP: 200, userLTHR: 170)
            .frame(height: 140)
            .padding(8)
            .background(Color.secondary.opacity(0.05))
            .cornerRadius(12)
    }
    .padding()
}

#Preview("Workout Graph") {
    let workout = StructuredWorkout(
        name: "Threshold Intervals",
        description: "Hard work",
        steps: [
            WorkoutStep(duration: 300, targetPowerPercent: 0.5),
            WorkoutStep(duration: 600, targetPowerPercent: 0.9, endTargetPowerPercent: 1.0),
            WorkoutStep(duration: 300, targetPowerPercent: 0.5)
        ]
    )
    
    VStack(alignment: .leading) {
        Text("Structured Workout Graph").font(.headline)
        WorkoutGraphView(workout: workout, userFTP: 250, userLTHR: 170, chartPoints: [])
            .frame(height: 140)
            .padding(8)
            .background(Color.secondary.opacity(0.05))
            .cornerRadius(12)
    }
    .padding()
}

#Preview("Workout Row") {
    let workout = StructuredWorkout(
        name: "Tabata Sprints",
        description: "20s on, 10s off.",
        steps: [
            WorkoutStep(duration: 300, targetPowerPercent: 0.5),
            WorkoutStep(duration: 20, targetPowerPercent: 1.5),
            WorkoutStep(duration: 10, targetPowerPercent: 0.4)
        ]
    )
    
    List {
        WorkoutRowView(workout: workout, userFTP: 250, userLTHR: 170)
    }
}

struct GenericMetricGraphView: View {
    let field: DataFieldType
    @Bindable var recorder: SessionRecorder
    let chartPoints: [Trackpoint]
    let userFTP: Double
    let userLTHR: Double
    
    var body: some View {
        Chart {
            ForEach(chartPoints) { pt in
                if let value = valueForField(pt) {
                    LineMark(
                        x: .value("Time", pt.time),
                        y: .value(field.rawValue, value)
                    )
                    .foregroundStyle(field.color)
                }
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(position: .leading) { _ in
                AxisGridLine()
                AxisValueLabel().font(.system(size: 8, design: .monospaced))
            }
        }
    }
    
    internal func valueForField(_ pt: Trackpoint) -> Double? {
        switch field {
        case .currentHR: return pt.hr.map(Double.init)
        case .currentPower: return pt.power.map(Double.init)
        case .cadence: return pt.cadence.map(Double.init)
        case .speed: return pt.speed.map { $0 * 3.6 } // Display in km/h matching DataFieldType.speed
        default: return nil
        }
    }
}

struct GraphFactoryView: View {
    let type: GraphType
    @Bindable var recorder: SessionRecorder
    let chartPoints: [Trackpoint]
    let workoutManager: WorkoutSessionManager
    let settings: any SettingsProvider
    
    var body: some View {
        Group {
            switch type {
            case .workout:
                if let workout = workoutManager.selectedWorkout {
                    WorkoutGraphView(
                        workout: workout,
                        userFTP: workoutManager.effectiveErgFTP,
                        userLTHR: Double(settings.userLTHR),
                        elapsedTime: workoutManager.effectiveWorkoutTime,
                        recorder: recorder,
                        chartPoints: chartPoints,
                        sessionStartTime: workoutManager.sessionStartTime,
                        scale: workoutManager.workoutDifficultyScale
                    )
                } else {
                    SessionGraphView(
                        recorder: recorder,
                        chartPoints: chartPoints,
                        userFTP: settings.userFTP,
                        userLTHR: Double(settings.userLTHR)
                    )
                }
            case .dfaAlpha1:
                DFAAlpha1ChartView(recorder: recorder, chartPoints: chartPoints)
            case .metric(let field):
                GenericMetricGraphView(
                    field: field,
                    recorder: recorder,
                    chartPoints: chartPoints,
                    userFTP: settings.userFTP,
                    userLTHR: Double(settings.userLTHR)
                )
            }
        }
        .padding(8)
    }
}

struct SwipeableGraphContainer: View {
    let graphs: [GraphType]
    @Bindable var recorder: SessionRecorder
    let chartPoints: [Trackpoint]
    let workoutManager: WorkoutSessionManager
    let settings: any SettingsProvider
    
    @State private var selection = 0
    @State private var isHovering = false
    
    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                #if os(iOS)
                TabView(selection: $selection) {
                    ForEach(0..<graphs.count, id: \.self) { index in
                        graphContent(at: index)
                            .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                #else
                graphContent(at: selection)
                    .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)))
                    .id(selection)
                
                if graphs.count > 1 && isHovering {
                    HStack {
                        if selection > 0 {
                            Button {
                                withAnimation(.easeInOut) { selection -= 1 }
                            } label: {
                                Image(systemName: "chevron.left.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(.secondary)
                                    .background(Circle().fill(.background))
                            }
                            .buttonStyle(.plain)
                            .padding(.leading, 8)
                        }
                        
                        Spacer()
                        
                        if selection < graphs.count - 1 {
                            Button {
                                withAnimation(.easeInOut) { selection += 1 }
                            } label: {
                                Image(systemName: "chevron.right.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(.secondary)
                                    .background(Circle().fill(.background))
                            }
                            .buttonStyle(.plain)
                            .padding(.trailing, 8)
                        }
                    }
                }
                #endif
            }
            .onHover { isHovering = $0 }
            
            HStack(spacing: 6) {
                if graphs.count > 1 {
                    ForEach(0..<graphs.count, id: \.self) { index in
                        Circle()
                            .fill(index == selection ? Color.primary : Color.secondary.opacity(0.3))
                            .frame(width: 4, height: 4)
                            .onTapGesture {
                                withAnimation { selection = index }
                            }
                    }
                    
                    Spacer()
                }
                
                if selection < graphs.count {
                    Text(graphs[selection].title)
                        .font(.system(size: 8, weight: .black))
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
        }
        .background(Color.secondary.opacity(0.05))
        .cornerRadius(16)
        .onChange(of: graphs.count, initial: true) { _, newCount in
            if newCount == 0 {
                selection = 0
            } else if selection >= newCount {
                selection = newCount - 1
            }
        }
    }

    @ViewBuilder
    private func graphContent(at index: Int) -> some View {
        if index < graphs.count {
            GraphFactoryView(
                type: graphs[index],
                recorder: recorder,
                chartPoints: chartPoints,
                workoutManager: workoutManager,
                settings: settings
            )
        }
    }
}
