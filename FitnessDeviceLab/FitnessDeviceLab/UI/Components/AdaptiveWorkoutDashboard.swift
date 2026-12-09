import SwiftUI

struct AdaptiveWorkoutDashboard: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Bindable var viewModel: WorkoutPlayerViewModel
    let settings: any SettingsProvider
    
    var body: some View {
        GeometryReader { geo in
            if geo.size.width > 800 && horizontalSizeClass != .compact {
                // Landscape Lab Mode (Stacked)
                HStack(spacing: 0) {
                    ScrollView {
                        VStack(spacing: 32) {
                            if viewModel.workoutManager.recorderA.hasAnySensor && viewModel.workoutManager.recorderB.hasAnySensor {
                                comparisonHeader
                                    .padding(.top, 8)
                            }
                            
                            ForEach(viewModel.workoutManager.activeProfile.pages) { page in
                                VStack(spacing: 32) {
                                    if viewModel.workoutManager.recorderA.hasAnySensor {
                                        SensorSetStackedSectionView(
                                            title: "SET A",
                                            color: .blue,
                                            recorder: viewModel.workoutManager.recorderA,
                                            fields: page.fields,
                                            chartPoints: viewModel.chartPointsA,
                                            deviceNames: viewModel.deviceNames(recorder: viewModel.workoutManager.recorderA),
                                            activeGraphs: viewModel.workoutManager.activeProfile.graphs,
                                            workoutManager: viewModel.workoutManager,
                                            settings: viewModel.settings
                                        )
                                    }
                                    
                                    if viewModel.workoutManager.recorderA.hasAnySensor && viewModel.workoutManager.recorderB.hasAnySensor {
                                        Divider().padding(.horizontal)
                                    }
                                    
                                    if viewModel.workoutManager.recorderB.hasAnySensor {
                                        SensorSetStackedSectionView(
                                            title: "SET B",
                                            color: .purple,
                                            recorder: viewModel.workoutManager.recorderB,
                                            fields: page.fields,
                                            chartPoints: viewModel.chartPointsB,
                                            deviceNames: viewModel.deviceNames(recorder: viewModel.workoutManager.recorderB),
                                            activeGraphs: viewModel.workoutManager.activeProfile.graphs,
                                            workoutManager: viewModel.workoutManager,
                                            settings: viewModel.settings
                                        )
                                    }
                                }
                                
                                if page.id != viewModel.workoutManager.activeProfile.pages.last?.id {
                                    Rectangle()
                                        .fill(Color.secondary.opacity(0.2))
                                        .frame(height: 8)
                                        .padding(.vertical)
                                }
                            }
                        }
                        .padding(.vertical)
                    }
                    
                    Divider()
                    
                    // Laps History sidebar
                    LapsHistoryView(workoutManager: viewModel.workoutManager, settings: viewModel.settings)
                        .frame(width: 300)
                        .background(Color.secondary.opacity(0.05))
                }
            } else {
                // Portrait/Mobile Mode
                #if os(macOS)
                macOSCustomPaging
                #else
                TabView {
                    ForEach(viewModel.workoutManager.activeProfile.pages) { page in
                        dashboardPage(page: page)
                    }
                    LapsHistoryView(workoutManager: viewModel.workoutManager, settings: viewModel.settings)
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                #endif
            }
        }
    }

    #if os(macOS)
    @State private var dashboardSelection = 0
    @State private var dashboardHovering = false

    private var macOSCustomPaging: some View {
        let totalPages = viewModel.workoutManager.activeProfile.pages.count + 1 // +1 for LapsHistoryView
        return VStack(spacing: 0) {
            ZStack {
                if dashboardSelection < viewModel.workoutManager.activeProfile.pages.count {
                    dashboardPage(page: viewModel.workoutManager.activeProfile.pages[dashboardSelection])
                        .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)))
                        .id(dashboardSelection)
                } else {
                    LapsHistoryView(workoutManager: viewModel.workoutManager, settings: viewModel.settings)
                        .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)))
                        .id(dashboardSelection)
                }

                if totalPages > 1 && dashboardHovering {
                    HStack {
                        if dashboardSelection > 0 {
                            Button {
                                withAnimation(.easeInOut) { dashboardSelection -= 1 }
                            } label: {
                                Image(systemName: "chevron.left.circle.fill")
                                    .font(.largeTitle)
                                    .foregroundStyle(.secondary)
                                    .background(Circle().fill(.background))
                            }
                            .buttonStyle(.plain)
                            .padding(.leading, 16)
                        }

                        Spacer()

                        if dashboardSelection < totalPages - 1 {
                            Button {
                                withAnimation(.easeInOut) { dashboardSelection += 1 }
                            } label: {
                                Image(systemName: "chevron.right.circle.fill")
                                    .font(.largeTitle)
                                    .foregroundStyle(.secondary)
                                    .background(Circle().fill(.background))
                            }
                            .buttonStyle(.plain)
                            .padding(.trailing, 16)
                        }
                    }
                }
            }
            .onHover { dashboardHovering = $0 }

            HStack(spacing: 4) {
                ForEach(0..<totalPages, id: \.self) { index in
                    Button {
                        withAnimation { dashboardSelection = index }
                    } label: {
                        Circle()
                            .fill(index == dashboardSelection ? Color.primary : Color.secondary.opacity(0.35))
                            .frame(width: 8, height: 8)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dashboard Page \(index + 1) of \(totalPages)")
                }
            }
            .padding(.vertical, 6)
        }
    }
    #endif

    @ViewBuilder
    private func dashboardPage(page: DataPage) -> some View {
        ScrollView {
            VStack(spacing: 32) {
                if viewModel.workoutManager.recorderA.hasAnySensor {
                    SensorSetSectionView(
                        title: "SET A",
                        color: Color.blue,
                        recorder: viewModel.workoutManager.recorderA,
                        fields: page.fields,
                        chartPoints: viewModel.chartPointsA,
                        deviceNames: viewModel.deviceNames(recorder: viewModel.workoutManager.recorderA),
                        activeGraphs: viewModel.workoutManager.activeProfile.graphs,
                        workoutManager: viewModel.workoutManager,
                        settings: viewModel.settings
                    )
                }
                
                if viewModel.workoutManager.recorderA.hasAnySensor && viewModel.workoutManager.recorderB.hasAnySensor {
                    Divider().padding(.horizontal)
                }
                
                if viewModel.workoutManager.recorderB.hasAnySensor {
                    SensorSetSectionView(
                        title: "SET B",
                        color: Color.purple,
                        recorder: viewModel.workoutManager.recorderB,
                        fields: page.fields,
                        chartPoints: viewModel.chartPointsB,
                        deviceNames: viewModel.deviceNames(recorder: viewModel.workoutManager.recorderB),
                        activeGraphs: viewModel.workoutManager.activeProfile.graphs,
                        workoutManager: viewModel.workoutManager,
                        settings: viewModel.settings
                    )
                }
            }
            .padding(.vertical)
        }
    }
    
    private var comparisonHeader: some View {
        HStack(spacing: 20) {
            Spacer()
            let pwrA = Double(viewModel.workoutManager.recorderA.powerSource?.cyclingPower ?? 0)
            let pwrB = Double(viewModel.workoutManager.recorderB.powerSource?.cyclingPower ?? 0)
            let pwrDelta = pwrA - pwrB
            let pwrPct = pwrB > 0 ? (pwrDelta / pwrB) * 100 : 0
            
            comparisonBadge(label: "PWR Δ", value: "\(Int(abs(pwrDelta)))W", percent: String(format: "%.1f%%", abs(pwrPct)), color: pwrColor(percent: pwrPct))
            
            let hrA = Double(viewModel.workoutManager.recorderA.hrSource?.heartRate ?? 0)
            let hrB = Double(viewModel.workoutManager.recorderB.hrSource?.heartRate ?? 0)
            let hrDelta = hrA - hrB
            
            comparisonBadge(label: "HR Δ", value: "\(Int(abs(hrDelta)))", percent: "BPM", color: hrColor(delta: hrDelta))
            Spacer()
        }
        .padding(.horizontal)
    }
    
    @ViewBuilder
    private func comparisonBadge(label: String, value: String, percent: String, color: Color) -> some View {
        HStack(spacing: 8) {
            Text(label).font(.caption2.weight(.black)).foregroundColor(.secondary)
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text(value).font(.system(.callout, design: .monospaced).weight(.bold))
                Text(percent).font(.caption2.weight(.medium)).foregroundColor(.secondary)
            }
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(color.opacity(0.1)).cornerRadius(8)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(color.opacity(0.3), lineWidth: 1))
        }
    }
    
    private func pwrColor(percent: Double) -> Color {
        let absPct = abs(percent)
        if absPct < 3.0 { return .green }
        if absPct < 7.0 { return .orange }
        return .red
    }
    
    private func hrColor(delta: Double) -> Color {
        let absDelta = abs(delta)
        if absDelta < 3.0 { return .green }
        if absDelta < 6.0 { return .orange }
        return .red
    }
}

// MARK: - Sub-views for Performance

struct SensorSetStackedSectionView: View {
    let title: String
    let color: Color
    let recorder: SessionRecorder
    let fields: [DataFieldType]
    let chartPoints: [Trackpoint]
    let deviceNames: String
    let activeGraphs: [GraphType]
    let workoutManager: WorkoutSessionManager
    let settings: any SettingsProvider
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header Row: Info + Primary Metrics
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Label(title, systemImage: title == "SET A" ? "1.circle.fill" : "2.circle.fill")
                        .font(.caption.weight(.black))
                        .foregroundColor(color)
                    Text(deviceNames)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                // Primary Quick-Glance Data
                HStack(spacing: 24) {
                    QuickMetricView(label: "PWR", value: recorder.powerSource?.cyclingPower.map(String.init) ?? "--", unit: "W", color: .powerAccent)
                    QuickMetricView(label: "HR", value: recorder.hrSource?.heartRate.map(String.init) ?? "--", unit: "BPM", color: .red)
                    QuickMetricView(label: "CAD", value: recorder.cadenceSource?.cadence.map(String.init) ?? "--", unit: "RPM", color: .blue)
                }
            }
            .padding(.horizontal)
            
            // Full Width Graph
            SwipeableGraphContainer(
                graphs: activeGraphs,
                recorder: recorder,
                chartPoints: chartPoints,
                workoutManager: workoutManager,
                settings: settings
            )
            .frame(height: 180)
            .padding(.horizontal)
            
            // Detailed Data Grid
            DataFieldGrid(
                engine: recorder.engine,
                fields: fields,
                settings: settings
            )
            .padding(.horizontal)
        }
    }
}

struct SensorSetSectionView: View {
    let title: String
    let color: Color
    let recorder: SessionRecorder
    let fields: [DataFieldType]
    let chartPoints: [Trackpoint]
    let deviceNames: String
    let activeGraphs: [GraphType]
    let workoutManager: WorkoutSessionManager
    let settings: any SettingsProvider
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Label(title, systemImage: title == "SET A" ? "1.circle.fill" : "2.circle.fill")
                        .font(.caption.weight(.black))
                        .foregroundColor(color)
                    Text(deviceNames)
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                HStack(spacing: 14) {
                    if recorder.powerSource != nil {
                        QuickMetricView(label: "PWR", value: recorder.powerSource?.cyclingPower.map(String.init) ?? "--", unit: "W", color: .powerAccent)
                    }
                    if recorder.hrSource != nil {
                        QuickMetricView(label: "HR", value: recorder.hrSource?.heartRate.map(String.init) ?? "--", unit: "BPM", color: .red)
                    }
                    if recorder.cadenceSource != nil {
                        QuickMetricView(label: "CAD", value: recorder.cadenceSource?.cadence.map(String.init) ?? "--", unit: "RPM", color: .blue)
                    }
                }
            }
            .padding(.horizontal)
            
            SwipeableGraphContainer(
                graphs: activeGraphs,
                recorder: recorder,
                chartPoints: chartPoints,
                workoutManager: workoutManager,
                settings: settings
            )
            .frame(height: 180)
            .padding(.horizontal)
            
            DataFieldGrid(
                engine: recorder.engine,
                fields: fields,
                settings: settings
            )
            .padding(.horizontal)
        }
    }
}

struct QuickMetricView: View {
    let label: String
    let value: String
    let unit: String
    let color: Color
    
    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(label).font(.caption2.weight(.black)).foregroundColor(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(.title3, design: .rounded).weight(.bold))
                    .monospacedDigit()
                Text(unit).font(.caption2.weight(.bold)).foregroundColor(.secondary)
            }
            .foregroundColor(color)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
        .accessibilityValue("\(value) \(unit)")
    }
}
