import SwiftUI

/// Active analytics view below the graph on the workout dashboard.
enum DashboardAnalyticsTab: String, CaseIterable, Identifiable {
    case ride = "Ride Analytics"
    case lap = "Lap Analytics"
    case lapsHistory = "Laps"
    
    var id: String { rawValue }
}

struct AdaptiveWorkoutDashboard: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Bindable var viewModel: WorkoutPlayerViewModel
    let settings: any SettingsProvider
    var profileRepository: ActivityProfileRepository = .shared
    
    @State private var selectedSet: ActiveSensorSet = .setA
    @State private var selectedAnalyticsTab: DashboardAnalyticsTab = .ride
    @State private var altitudeReference: AltitudePowerReference = .current
    
    @State private var isEditingPinned: Bool = false
    @State private var isEditingAnalytics: Bool = false
    @State private var showingPinnedPopover: Bool = false
    @State private var showingAnalyticsPopover: Bool = false
    @State private var compactPickerZone: DashboardMetricZone? = nil
    
    private var hasA: Bool { viewModel.workoutManager.recorderA.hasAnySensor }
    private var hasB: Bool { viewModel.workoutManager.recorderB.hasAnySensor }
    private var isDual: Bool { hasA && hasB }
    private var hasAnySensor: Bool { hasA || hasB }
    
    private var effectiveSelectedSet: ActiveSensorSet {
        if isDual { return selectedSet }
        return hasA ? .setA : .setB
    }
    
    private var activeRecorder: SessionRecorder {
        effectiveSelectedSet == .setA ? viewModel.workoutManager.recorderA : viewModel.workoutManager.recorderB
    }
    
    private var activeProfile: ActivityProfile {
        viewModel.workoutManager.activeProfile
    }
    
    private var currentAnalyticsZone: DashboardMetricZone {
        selectedAnalyticsTab == .lap ? .lapAnalytics : .rideAnalytics
    }
    
    var body: some View {
        GeometryReader { geo in
            let isWideLayout = geo.size.width > 800 && horizontalSizeClass != .compact
            let chartHeight: CGFloat = isWideLayout
                ? min(230, max(170, geo.size.height * 0.30))
                : 145
            
            VStack(spacing: 0) {
                // 1. Permanently Pinned Live Metrics Bar (never scrolls away)
                if hasAnySensor {
                    pinnedBarView(isWide: isWideLayout)
                    Divider()
                }
                
                // 2. Main Workspace
                if isWideLayout {
                    // iPad Pro 13" Landscape Priority: Graph + Ride/Lap Analytics on Left, Laps History on Right
                    HStack(spacing: 0) {
                        ScrollView {
                            mainAnalyticsWorkspace(isWide: true, chartHeight: chartHeight)
                                .padding(.vertical, 12)
                        }
                        
                        Divider()
                        
                        LapsHistoryView(
                            workoutManager: viewModel.workoutManager,
                            settings: viewModel.settings,
                            altitudeReference: altitudeReference
                        )
                        .frame(width: 320)
                        .background(Color.secondary.opacity(0.04))
                    }
                } else {
                    // Compact / Portrait Mode: Ride | Lap | Laps History switcher
                    VStack(spacing: 0) {
                        compactSectionPicker
                            .padding(.horizontal, 12)
                            .padding(.top, 6)
                            .padding(.bottom, 4)
                        
                        if selectedAnalyticsTab == .lapsHistory {
                            LapsHistoryView(
                                workoutManager: viewModel.workoutManager,
                                settings: viewModel.settings,
                                altitudeReference: altitudeReference
                            )
                        } else {
                            ScrollView {
                                mainAnalyticsWorkspace(isWide: false, chartHeight: chartHeight)
                                    .padding(.vertical, 6)
                            }
                        }
                    }
                }
            }
            .onChange(of: isWideLayout) { _, nowWide in
                if nowWide && selectedAnalyticsTab == .lapsHistory {
                    selectedAnalyticsTab = .ride
                }
            }
            .onChange(of: isDual) { _, nowDual in
                if !nowDual {
                    selectedSet = hasA ? .setA : .setB
                }
            }
            .onChange(of: selectedAnalyticsTab) { _, _ in
                isEditingAnalytics = false
            }
            .sheet(item: $compactPickerZone) { zone in
                LiveMetricPickerView(
                    zone: zone,
                    isDual: isDual,
                    fields: binding(for: zone)
                ) { updated in
                    persistFields(updated, for: zone)
                }
                .presentationDetents([.medium, .large])
            }
        }
    }
    
    // MARK: - Permanently Pinned Live Telemetry Bar
    
    private func pinnedBarView(isWide: Bool) -> some View {
        PinnedMetricsBar(
            fields: activeProfile.pinnedMetrics,
            activeRecorder: activeRecorder,
            recorderA: viewModel.workoutManager.recorderA,
            recorderB: viewModel.workoutManager.recorderB,
            deviceNames: viewModel.deviceNames(recorder: activeRecorder),
            isDual: isDual,
            isWide: isWide,
            altitudeReference: altitudeReference,
            settings: settings,
            selectedSet: Binding(
                get: { effectiveSelectedSet },
                set: { selectedSet = $0 }
            ),
            isEditing: $isEditingPinned,
            onOpenPicker: {
                if isWide {
                    showingPinnedPopover = true
                } else {
                    compactPickerZone = .pinned
                }
            },
            onRemove: { field in
                removeField(field, from: .pinned)
            },
            onMoveLeft: { field in
                moveField(field, in: .pinned, delta: -1)
            },
            onMoveRight: { field in
                moveField(field, in: .pinned, delta: 1)
            }
        )
        .popover(isPresented: $showingPinnedPopover, arrowEdge: .top) {
            LiveMetricPickerView(
                zone: .pinned,
                isDual: isDual,
                fields: binding(for: .pinned)
            ) { updated in
                persistFields(updated, for: .pinned)
            }
            .frame(minWidth: 380, idealWidth: 420, minHeight: 460, idealHeight: 540)
        }
    }
    
    // MARK: - Main Workspace (Graph + Altitude Context + Ride/Lap Analytics)
    
    @ViewBuilder
    private func mainAnalyticsWorkspace(isWide: Bool, chartHeight: CGFloat) -> some View {
        VStack(spacing: isWide ? 12 : 10) {
            // 1. Unified Live Graph
            if hasAnySensor {
                UnifiedDashboardGraphCard(
                    viewModel: viewModel,
                    settings: settings,
                    chartHeight: chartHeight
                )
                .padding(.horizontal, isWide ? 16 : 12)
            }
            
            // 2. Compact Altitude Context & Reference Switcher
            if hasAnySensor {
                AltitudeContextBar(
                    engine: activeRecorder.engine,
                    settings: settings,
                    altitudeReference: $altitudeReference
                )
                .padding(.horizontal, isWide ? 16 : 12)
            }
            
            // 3. Ride / Lap Analytics Switcher & Mid-Ride Customize Bar
            if hasAnySensor {
                analyticsSectionHeader(isWide: isWide)
                    .padding(.horizontal, isWide ? 16 : 12)
                
                analyticsGridSection(isWide: isWide)
                    .padding(.horizontal, isWide ? 16 : 12)
            }
        }
    }
    
    private func analyticsSectionHeader(isWide: Bool) -> some View {
        HStack(spacing: 10) {
            if isWide {
                Picker("Analytics View", selection: $selectedAnalyticsTab) {
                    Text("Ride Analytics").tag(DashboardAnalyticsTab.ride)
                    Text("Lap Analytics (Lap \(max(1, viewModel.workoutManager.laps.count)))").tag(DashboardAnalyticsTab.lap)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 380)
                .accessibilityIdentifier("dashboard_analytics_picker")
            } else {
                Text(currentAnalyticsZone.rawValue.uppercased())
                    .font(.caption.weight(.black))
                    .foregroundColor(.secondary)
            }
            
            Spacer(minLength: 8)
            
            let currentFields = visibleAnalyticsFields(for: currentAnalyticsZone)
            if !currentFields.isEmpty {
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        isEditingAnalytics.toggle()
                    }
                    WorkoutFeedback.adjustment()
                } label: {
                    Text(isEditingAnalytics ? "Done" : "Edit")
                        .font(.caption.weight(.bold))
                        .foregroundColor(isEditingAnalytics ? .white : .secondary)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 32)
                        .background(isEditingAnalytics ? Color.accentColor : Color.secondary.opacity(0.12))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("analytics_metrics_edit_button")
            }
            
            Button {
                isEditingAnalytics = false
                if isWide {
                    showingAnalyticsPopover = true
                } else {
                    compactPickerZone = currentAnalyticsZone
                }
            } label: {
                Label("Metrics", systemImage: "plus")
                    .font(.caption.weight(.bold))
                    .foregroundColor(.accentColor)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 32)
                    .background(Color.accentColor.opacity(0.12))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add or remove \(currentAnalyticsZone.shortTitle.lowercased())")
            .accessibilityIdentifier("analytics_metrics_customize_button")
            .popover(isPresented: $showingAnalyticsPopover, arrowEdge: .top) {
                LiveMetricPickerView(
                    zone: currentAnalyticsZone,
                    isDual: isDual,
                    fields: binding(for: currentAnalyticsZone)
                ) { updated in
                    persistFields(updated, for: currentAnalyticsZone)
                }
                .frame(minWidth: 380, idealWidth: 420, minHeight: 460, idealHeight: 540)
            }
        }
    }
    
    @ViewBuilder
    private func analyticsGridSection(isWide: Bool) -> some View {
        let zone = currentAnalyticsZone
        let visibleFields = visibleAnalyticsFields(for: zone)
        
        if visibleFields.isEmpty {
            Button {
                if isWide {
                    showingAnalyticsPopover = true
                } else {
                    compactPickerZone = zone
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "plus.circle.fill")
                    Text("Add \(zone.shortTitle)")
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundColor(.accentColor)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
                .background(Color.accentColor.opacity(0.08))
                .cornerRadius(12)
            }
            .buttonStyle(.plain)
        } else {
            DataFieldGrid(
                engine: activeRecorder.engine,
                fields: visibleFields,
                settings: settings,
                recorderA: viewModel.workoutManager.recorderA,
                recorderB: viewModel.workoutManager.recorderB,
                altitudeReference: altitudeReference,
                isWide: isWide,
                isEditing: isEditingAnalytics,
                onRemove: { resolved in
                    let raw = rawFieldMatching(resolved, in: zone)
                    removeField(raw, from: zone)
                },
                onMoveLeft: { resolved in
                    let raw = rawFieldMatching(resolved, in: zone)
                    moveField(raw, in: zone, delta: -1)
                },
                onMoveRight: { resolved in
                    let raw = rawFieldMatching(resolved, in: zone)
                    moveField(raw, in: zone, delta: 1)
                },
                onPinToBar: { resolved in
                    let raw = rawFieldMatching(resolved, in: zone)
                    pinFieldToBar(raw)
                }
            )
            .accessibilityIdentifier(zone == .rideAnalytics ? "ride_analytics_grid" : "lap_analytics_grid")
        }
    }
    
    private var compactSectionPicker: some View {
        Picker("Dashboard View", selection: $selectedAnalyticsTab) {
            Text("Ride").tag(DashboardAnalyticsTab.ride)
            Text("Lap").tag(DashboardAnalyticsTab.lap)
            Text("Laps (\(viewModel.workoutManager.laps.count))").tag(DashboardAnalyticsTab.lapsHistory)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityIdentifier("dashboard_section_picker")
    }
    
    // MARK: - Field Resolution & Live Profile Persistence
    
    private func rawFields(for zone: DashboardMetricZone) -> [DataFieldType] {
        switch zone {
        case .pinned: return activeProfile.pinnedMetrics
        case .rideAnalytics: return activeProfile.rideAnalyticsFields
        case .lapAnalytics: return activeProfile.lapAnalyticsFields
        }
    }
    
    private func visibleAnalyticsFields(for zone: DashboardMetricZone) -> [DataFieldType] {
        var seen = Set<DataFieldType>()
        var result: [DataFieldType] = []
        for field in rawFields(for: zone) {
            let resolved = field.resolved(for: altitudeReference)
            guard resolved.isAvailable(recorderA: viewModel.workoutManager.recorderA, recorderB: viewModel.workoutManager.recorderB) else {
                continue
            }
            if seen.insert(resolved).inserted {
                result.append(resolved)
            }
        }
        return result
    }
    
    private func rawFieldMatching(_ resolved: DataFieldType, in zone: DashboardMetricZone) -> DataFieldType {
        rawFields(for: zone).first { $0.resolved(for: altitudeReference) == resolved } ?? resolved
    }
    
    private func binding(for zone: DashboardMetricZone) -> Binding<[DataFieldType]> {
        Binding(
            get: { rawFields(for: zone) },
            set: { persistFields($0, for: zone) }
        )
    }
    
    private func persistFields(_ updatedFields: [DataFieldType], for zone: DashboardMetricZone) {
        var updatedProfile = viewModel.workoutManager.activeProfile
        switch zone {
        case .pinned:
            updatedProfile.pinnedMetrics = updatedFields
        case .rideAnalytics:
            updatedProfile.rideAnalyticsFields = updatedFields
        case .lapAnalytics:
            updatedProfile.lapAnalyticsFields = updatedFields
        }
        viewModel.workoutManager.activeProfile = updatedProfile
        profileRepository.update(updatedProfile)
    }
    
    private func removeField(_ field: DataFieldType, from zone: DashboardMetricZone) {
        var updated = rawFields(for: zone)
        updated.removeAll { $0 == field }
        persistFields(updated, for: zone)
        WorkoutFeedback.adjustment()
    }
    
    private func moveField(_ field: DataFieldType, in zone: DashboardMetricZone, delta: Int) {
        var updated = rawFields(for: zone)
        guard let index = updated.firstIndex(of: field) else { return }
        let target = index + delta
        guard updated.indices.contains(target) else { return }
        updated.swapAt(index, target)
        persistFields(updated, for: zone)
        WorkoutFeedback.adjustment()
    }
    
    private func pinFieldToBar(_ field: DataFieldType) {
        var updated = activeProfile.pinnedMetrics
        if !updated.contains(field) {
            updated.append(field)
            persistFields(updated, for: .pinned)
            WorkoutFeedback.adjustment()
        }
    }
}

// MARK: - Altitude Context Bar

struct AltitudeContextBar: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    var engine: DataFieldEngine
    let settings: any SettingsProvider
    @Binding var altitudeReference: AltitudePowerReference
    
    var body: some View {
        let summary = AltitudeContextSummary.compute(
            currentAltitude: engine.currentAltitude,
            ftpAltitude: settings.ftpAltitude,
            userFTP: settings.userFTP,
            reference: altitudeReference,
            unitSystem: settings.unitSystem
        )
        
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "mountain.2.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.teal)
                
                Text(summary.elevationText)
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                
                Text(summary.capacityBadgeText)
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background((summary.isAtAltitude ? Color.teal : Color.green).opacity(0.15))
                    .foregroundColor(summary.isAtAltitude ? .teal : .green)
                    .cornerRadius(4)
                
                if horizontalSizeClass != .compact {
                    Text(summary.ftpSummaryText)
                        .font(.caption2.weight(.medium))
                        .foregroundColor(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
                
                Spacer(minLength: 4)
                
                Picker("Altitude Power Reference", selection: $altitudeReference) {
                    ForEach(AltitudePowerReference.allCases) { ref in
                        Text(ref.rawValue).tag(ref)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: horizontalSizeClass == .compact ? 196 : 230)
                .accessibilityIdentifier("altitude_reference_picker")
            }
            
            if horizontalSizeClass == .compact {
                Text(summary.ftpSummaryText)
                    .font(.caption2.weight(.medium))
                    .foregroundColor(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color.teal.opacity(0.08))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.teal.opacity(0.22), lineWidth: 1)
        )
    }
}
