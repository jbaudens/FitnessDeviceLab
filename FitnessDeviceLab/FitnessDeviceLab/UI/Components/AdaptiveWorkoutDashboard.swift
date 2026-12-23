import SwiftUI

struct AdaptiveWorkoutDashboard: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Bindable var viewModel: WorkoutPlayerViewModel
    let settings: any SettingsProvider
    
    @State private var selectedPageIndex: Int = 0
    @State private var altitudeReference: AltitudePowerReference = .seaLevel
    
    private var hasA: Bool { viewModel.workoutManager.recorderA.hasAnySensor }
    private var hasB: Bool { viewModel.workoutManager.recorderB.hasAnySensor }
    private var isDual: Bool { hasA && hasB }
    private var pages: [DataPage] { viewModel.workoutManager.activeProfile.pages }
    
    private var primaryRecorder: SessionRecorder {
        hasA ? viewModel.workoutManager.recorderA : viewModel.workoutManager.recorderB
    }
    
    var body: some View {
        GeometryReader { geo in
            let isWideLayout = geo.size.width > 800 && horizontalSizeClass != .compact
            
            Group {
                if isWideLayout {
                    // Wide / Landscape Lab Mode: Single unified graph + metrics on left, Laps pinned on right
                    HStack(spacing: 0) {
                        ScrollView {
                            dashboardCoreContent(isWide: true, chartHeight: 210)
                                .padding(.vertical, 12)
                        }
                        
                        Divider()
                        
                        LapsHistoryView(
                            workoutManager: viewModel.workoutManager,
                            settings: viewModel.settings,
                            altitudeReference: altitudeReference
                        )
                        .frame(width: 300)
                        .background(Color.secondary.opacity(0.05))
                    }
                } else {
                    // Compact / Portrait Mode: Unified section picker (Data Pages + Laps), zero nested paging conflicts
                    VStack(spacing: 0) {
                        compactSectionPicker
                            .padding(.horizontal, 12)
                            .padding(.top, 6)
                            .padding(.bottom, 4)
                        
                        if selectedPageIndex < pages.count {
                            ScrollView {
                                dashboardCoreContent(isWide: false, chartHeight: 140)
                                    .padding(.vertical, 6)
                            }
                        } else {
                            LapsHistoryView(
                                workoutManager: viewModel.workoutManager,
                                settings: viewModel.settings,
                                altitudeReference: altitudeReference
                            )
                        }
                    }
                }
            }
            .onChange(of: isWideLayout) { _, nowWide in
                if nowWide && selectedPageIndex >= pages.count {
                    selectedPageIndex = max(0, pages.count - 1)
                }
            }
            .onChange(of: pages.count) { _, newCount in
                if selectedPageIndex >= newCount && newCount > 0 {
                    selectedPageIndex = 0
                }
            }
        }
    }
    
    // MARK: - Core Unified Dashboard Content (Always 1 Graph!)
    
    @ViewBuilder
    private func dashboardCoreContent(isWide: Bool, chartHeight: CGFloat) -> some View {
        VStack(spacing: isWide ? 14 : 10) {
            // 1. Live Sensor Header & Dual Delta Strip
            if isDual {
                dualSensorHeader
                    .padding(.horizontal)
                liveComparisonDeltaStrip
            } else if hasA || hasB {
                singleSensorHeroHeader
                    .padding(.horizontal)
            }
            
            // 2. ONE Unified Graph (Dual A/B Overlay when 2 sets active; Single Set graph when 1 set active)
            if hasA || hasB {
                UnifiedDashboardGraphCard(
                    viewModel: viewModel,
                    settings: settings,
                    chartHeight: chartHeight
                )
                .padding(.horizontal)
            }
            
            // 3. Altitude Context & Reference Switcher (Sea Level vs Home)
            if hasA || hasB {
                AltitudeContextBar(
                    engine: primaryRecorder.engine,
                    settings: settings,
                    altitudeReference: $altitudeReference
                )
                .padding(.horizontal)
            }
            
            // 4. Page Selector in Wide Mode (Compact mode places it pinned at the top alongside Laps)
            if isWide && pages.count > 1 {
                HStack {
                    Picker("Metrics Page", selection: $selectedPageIndex) {
                        ForEach(0..<pages.count, id: \.self) { idx in
                            Text(pageTitle(at: idx, compact: false)).tag(idx)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 340)
                    Spacer()
                }
                .padding(.horizontal)
            }
            
            // 5. Metrics Section: Side-by-Side Comparison Matrix (Dual) or Adaptive Tile Grid (Single)
            if let page = activeDataPage {
                let resolvedFields = page.fields.map { $0.resolved(for: altitudeReference) }
                if isDual {
                    DualSensorComparisonTable(
                        fields: resolvedFields,
                        recorderA: viewModel.workoutManager.recorderA,
                        recorderB: viewModel.workoutManager.recorderB,
                        labelA: viewModel.deviceNames(recorder: viewModel.workoutManager.recorderA),
                        labelB: viewModel.deviceNames(recorder: viewModel.workoutManager.recorderB),
                        settings: settings
                    )
                    .padding(.horizontal)
                } else if hasA || hasB {
                    DataFieldGrid(
                        engine: primaryRecorder.engine,
                        fields: resolvedFields,
                        settings: settings
                    )
                    .padding(.horizontal)
                }
            }
        }
    }
    
    // MARK: - Section Pickers & Headers
    
    private var activeDataPage: DataPage? {
        guard !pages.isEmpty else { return nil }
        let safeIndex = min(max(0, selectedPageIndex), pages.count - 1)
        return pages[safeIndex]
    }
    
    private var compactSectionPicker: some View {
        Picker("Dashboard View", selection: $selectedPageIndex) {
            ForEach(0..<pages.count, id: \.self) { idx in
                Text(pageTitle(at: idx, compact: true)).tag(idx)
            }
            Text("Laps (\(viewModel.workoutManager.laps.count))").tag(pages.count)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .accessibilityIdentifier("dashboard_section_picker")
    }
    
    private func pageTitle(at index: Int, compact: Bool) -> String {
        guard index < pages.count else { return "Metrics" }
        let raw = pages[index].title
        if !raw.isEmpty {
            if compact {
                // Keep segmented labels crisp on narrow iPhones
                if raw == "Pacing & Altitude" { return "Pacing" }
                if raw == "Deep Analysis" { return "Analysis" }
                if raw == "DFA & Pacing" { return "DFA" }
                if raw == "HRV & Altitude" { return "HRV" }
            }
            return raw
        }
        return "Page \(index + 1)"
    }
    
    private var singleSensorHeroHeader: some View {
        let title = hasA ? "SET A" : "SET B"
        let color: Color = hasA ? .blue : .purple
        let recorder = primaryRecorder
        let deviceNames = viewModel.deviceNames(recorder: recorder)
        let actual3s = recorder.engine.liveStandard.power3s ?? recorder.engine.liveStandard.instant ?? recorder.powerSource?.cyclingPower
        let adj3s = altitudeReference == .seaLevel
            ? (recorder.engine.liveSeaLevel.power3s ?? recorder.engine.liveSeaLevel.instant)
            : (recorder.engine.liveHome.power3s ?? recorder.engine.liveHome.instant)
        let adjSubtitle = AltitudeContextSummary.adjustedPowerSubtitle(
            adjustedPower: adj3s,
            currentAltitude: recorder.engine.currentAltitude,
            ftpAltitude: settings.ftpAltitude,
            reference: altitudeReference
        )
        let reservePowerSubtitle = recorder.powerSource != nil
        
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Image(systemName: hasA ? "1.circle.fill" : "2.circle.fill")
                        .font(.caption.weight(.black))
                        .foregroundColor(color)
                    Text(title)
                        .font(.caption.weight(.black))
                        .foregroundColor(color)
                }
                Text(deviceNames)
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            
            Spacer(minLength: 8)
            
            HStack(spacing: 16) {
                if recorder.powerSource != nil {
                    QuickMetricView(
                        label: "3s PWR",
                        value: actual3s.map(String.init) ?? "--",
                        unit: "W",
                        color: .powerAccent,
                        subtitle: adjSubtitle,
                        subtitleColor: .teal,
                        reserveSubtitleSpace: reservePowerSubtitle
                    )
                }
                if recorder.hrSource != nil {
                    QuickMetricView(
                        label: "HR",
                        value: (recorder.engine.currentHR ?? recorder.hrSource?.heartRate).map(String.init) ?? "--",
                        unit: "BPM",
                        color: .red,
                        reserveSubtitleSpace: reservePowerSubtitle
                    )
                }
                if recorder.cadenceSource != nil {
                    QuickMetricView(
                        label: "CAD",
                        value: (recorder.engine.currentCadence ?? recorder.cadenceSource?.cadence).map(String.init) ?? "--",
                        unit: "RPM",
                        color: .blue,
                        reserveSubtitleSpace: reservePowerSubtitle
                    )
                }
            }
        }
    }
    
    private var dualSensorHeader: some View {
        HStack(spacing: 8) {
            sensorIdentityPill(
                title: "SET A",
                icon: "1.circle.fill",
                recorder: viewModel.workoutManager.recorderA,
                deviceNames: viewModel.deviceNames(recorder: viewModel.workoutManager.recorderA),
                color: .blue
            )
            
            sensorIdentityPill(
                title: "SET B",
                icon: "2.circle.fill",
                recorder: viewModel.workoutManager.recorderB,
                deviceNames: viewModel.deviceNames(recorder: viewModel.workoutManager.recorderB),
                color: .purple
            )
        }
    }
    
    private func sensorIdentityPill(
        title: String,
        icon: String,
        recorder: SessionRecorder,
        deviceNames: String,
        color: Color
    ) -> some View {
        let actual3s = recorder.engine.liveStandard.power3s ?? recorder.engine.liveStandard.instant ?? recorder.powerSource?.cyclingPower
        let adj3s = altitudeReference == .seaLevel
            ? (recorder.engine.liveSeaLevel.power3s ?? recorder.engine.liveSeaLevel.instant)
            : (recorder.engine.liveHome.power3s ?? recorder.engine.liveHome.instant)
        let showAdj = AltitudeContextSummary.hasMeaningfulPowerAdjustment(
            currentAltitude: recorder.engine.currentAltitude,
            ftpAltitude: settings.ftpAltitude,
            reference: altitudeReference
        ) && adj3s != nil
        let hr = recorder.engine.currentHR ?? recorder.hrSource?.heartRate
        
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.caption2.weight(.bold))
                    .foregroundColor(color)
                Text(title)
                    .font(.caption2.weight(.black))
                    .foregroundColor(color)
                Text(deviceNames)
                    .font(.caption2.weight(.medium))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if recorder.powerSource != nil {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(actual3s.map(String.init) ?? "--")
                            .font(.system(.headline, design: .rounded).weight(.bold))
                            .monospacedDigit()
                            .foregroundColor(.powerAccent)
                        Text("W")
                            .font(.caption2.weight(.bold))
                            .foregroundColor(.secondary)
                    }
                    if showAdj, let adj = adj3s {
                        Text("\(altitudeReference.shortLabel) \(adj)")
                            .font(.caption2.weight(.bold))
                            .monospacedDigit()
                            .foregroundColor(.teal)
                            .lineLimit(1)
                    }
                }
                
                if recorder.hrSource != nil {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(hr.map(String.init) ?? "--")
                            .font(.system(.subheadline, design: .rounded).weight(.bold))
                            .monospacedDigit()
                            .foregroundColor(.red)
                        Text("bpm")
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(color.opacity(0.08))
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(color.opacity(0.22), lineWidth: 1)
        )
    }
    
    @ViewBuilder
    private var liveComparisonDeltaStrip: some View {
        let badges = SensorComparisonCalculator.liveBadges(
            recorderA: viewModel.workoutManager.recorderA,
            recorderB: viewModel.workoutManager.recorderB
        )
        if !badges.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(badges) { badge in
                        comparisonBadge(badge)
                    }
                }
                .padding(.horizontal)
            }
        }
    }
    
    private func comparisonBadge(_ badge: ComparisonBadgeItem) -> some View {
        let color = badge.severity.color
        return VStack(alignment: .leading, spacing: 2) {
            Text(badge.label)
                .font(.caption2.weight(.black))
                .foregroundColor(.secondary)
            HStack(alignment: .lastTextBaseline, spacing: 4) {
                Text(badge.primaryText)
                    .font(.system(.callout, design: .monospaced).weight(.bold))
                    .foregroundColor(color == .secondary ? .primary : color)
                if !badge.secondaryText.isEmpty {
                    Text(badge.secondaryText)
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(color.opacity(0.1))
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(color.opacity(0.3), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(badge.label)
        .accessibilityValue("\(badge.primaryText) \(badge.secondaryText)")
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
                    Text("Local FTP \(summary.localFTP)W · \(summary.referenceFTPLabel) \(summary.referenceFTP)W")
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
                .frame(width: horizontalSizeClass == .compact ? 140 : 164)
                .accessibilityIdentifier("altitude_reference_picker")
            }
            
            if horizontalSizeClass == .compact {
                Text("Local FTP \(summary.localFTP)W · \(summary.referenceFTPLabel) \(summary.referenceFTP)W")
                    .font(.caption2.weight(.medium))
                    .foregroundColor(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.teal.opacity(0.08))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.teal.opacity(0.22), lineWidth: 1)
        )
    }
}

// MARK: - Side-by-Side Dual Sensor Comparison Table

struct DualSensorComparisonTable: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    let fields: [DataFieldType]
    var recorderA: SessionRecorder
    var recorderB: SessionRecorder
    let labelA: String
    let labelB: String
    let settings: any SettingsProvider
    
    private var isCompact: Bool { horizontalSizeClass == .compact }
    private var valueColumnWidth: CGFloat { isCompact ? 56 : 80 }
    private var deltaColumnWidth: CGFloat { isCompact ? 82 : 112 }
    private var columnSpacing: CGFloat { isCompact ? 6 : 8 }
    private var horizontalPadding: CGFloat { isCompact ? 10 : 12 }
    
    var body: some View {
        VStack(spacing: 0) {
            // Table Header
            HStack(spacing: columnSpacing) {
                Text("METRIC")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("SET A")
                    .foregroundColor(.blue)
                    .frame(width: valueColumnWidth, alignment: .trailing)
                Text("SET B")
                    .foregroundColor(.purple)
                    .frame(width: valueColumnWidth, alignment: .trailing)
                Text("Δ (A−B)")
                    .frame(width: deltaColumnWidth, alignment: .trailing)
            }
            .font(.caption2.weight(.black))
            .foregroundColor(.secondary)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, 8)
            .background(Color.secondary.opacity(0.08))
            
            Divider()
            
            ForEach(Array(fields.enumerated()), id: \.element.id) { index, field in
                let valA = field.value(for: recorderA.engine, settings: settings)
                let valB = field.value(for: recorderB.engine, settings: settings)
                let formattedA = valA.map { field.format($0, unitSystem: settings.unitSystem) } ?? "--"
                let formattedB = valB.map { field.format($0, unitSystem: settings.unitSystem) } ?? "--"
                let delta = SensorComparisonCalculator.fieldDelta(
                    field: field,
                    valueA: valA,
                    valueB: valB,
                    unitSystem: settings.unitSystem
                )
                let unit = field.unit(for: settings.unitSystem)
                
                HStack(spacing: columnSpacing) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(field.color)
                            .frame(width: 7, height: 7)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(field.compactLabel)
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            if !unit.isEmpty {
                                Text(unit)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    
                    Text(formattedA)
                        .font(.system(.subheadline, design: .rounded).weight(.bold))
                        .monospacedDigit()
                        .foregroundColor(valA != nil ? .primary : .secondary)
                        .frame(width: valueColumnWidth, alignment: .trailing)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    
                    Text(formattedB)
                        .font(.system(.subheadline, design: .rounded).weight(.bold))
                        .monospacedDigit()
                        .foregroundColor(valB != nil ? .primary : .secondary)
                        .frame(width: valueColumnWidth, alignment: .trailing)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    
                    Text(delta.text)
                        .font(.system(.caption2, design: .monospaced).weight(.bold))
                        .foregroundColor(delta.severity.color)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 3)
                        .background(delta.severity == .neutral ? Color.clear : delta.severity.color.opacity(0.12))
                        .cornerRadius(6)
                        .frame(width: deltaColumnWidth, alignment: .trailing)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, 8)
                .background(index.isMultiple(of: 2) ? Color.clear : Color.secondary.opacity(0.035))
                .accessibilityElement(children: .combine)
                .accessibilityLabel(field.compactLabel)
                .accessibilityValue("Set A \(formattedA), Set B \(formattedB), difference \(delta.text)")
                
                if index < fields.count - 1 {
                    Divider()
                        .padding(.leading, horizontalPadding)
                }
            }
        }
        .background(Color.secondary.opacity(0.04))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.secondary.opacity(0.15), lineWidth: 1)
        )
        .accessibilityIdentifier("dual_sensor_comparison_table")
    }
}

// MARK: - Quick Metric View

struct QuickMetricView: View {
    let label: String
    let value: String
    let unit: String
    let color: Color
    var subtitle: String? = nil
    var subtitleColor: Color = .secondary
    var reserveSubtitleSpace: Bool = false
    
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
            if let subtitle {
                Text(subtitle)
                    .font(.caption2.weight(.bold))
                    .monospacedDigit()
                    .foregroundColor(subtitleColor)
            } else if reserveSubtitleSpace {
                Text(" ")
                    .font(.caption2.weight(.bold))
                    .opacity(0)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
        .accessibilityValue(subtitle.map { "\(value) \(unit), \($0)" } ?? "\(value) \(unit)")
    }
}
