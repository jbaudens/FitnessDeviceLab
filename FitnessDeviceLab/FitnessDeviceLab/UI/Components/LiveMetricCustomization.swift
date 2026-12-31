import SwiftUI

/// Identifies which sensor set drives the live, ride, and lap metric tiles when both sets are connected.
public enum ActiveSensorSet: String, CaseIterable, Identifiable, Sendable {
    case setA = "SET A"
    case setB = "SET B"
    
    public var id: String { rawValue }
    
    public var color: Color {
        switch self {
        case .setA: return .blue
        case .setB: return .purple
        }
    }
    
    public var iconName: String {
        switch self {
        case .setA: return "1.circle.fill"
        case .setB: return "2.circle.fill"
        }
    }
}

/// Logical customizable dashboard metric section editable both pre-ride and mid-ride.
public enum DashboardMetricZone: String, Identifiable, Sendable {
    case pinned = "Pinned Live Metrics"
    case rideAnalytics = "Ride Analytics"
    case lapAnalytics = "Lap Analytics"
    
    public var id: String { rawValue }
    
    public var shortTitle: String {
        switch self {
        case .pinned: return "Pinned Metrics"
        case .rideAnalytics: return "Ride Metrics"
        case .lapAnalytics: return "Lap Metrics"
        }
    }
    
    public var subtitle: String {
        switch self {
        case .pinned: return "Always visible at the top of your ride dashboard."
        case .rideAnalytics: return "Session averages, load, and optional dual-set deltas."
        case .lapAnalytics: return "Current lap averages, pacing, and optional dual-set deltas."
        }
    }
    
    /// Curated recommended fields surfaced first when customizing this zone mid-ride.
    public var recommendedFields: [DataFieldType] {
        switch self {
        case .pinned:
            return [
                .power3s, .currentHR, .speed, .cadence,
                .currentPower, .power10s, .power30s, .wattsPerKg,
                .slPower3s, .powerBalance, .dfaAlpha1, .altitude
            ]
        case .rideAnalytics:
            return [
                .avgPower, .normalizedPower, .intensityFactor, .tss,
                .avgHR, .maxHR, .avgSpeed, .distance, .wattsPerKg, .avgCadence, .localFTP,
                .rideAvgPowerDelta, .rideNPDelta, .rideAvgHRDelta, .rideAvgCadenceDelta
            ]
        case .lapAnalytics:
            return [
                .lapAvgPower, .lapNP, .lapIF, .lapTSS,
                .lapAvgHR, .lapMaxHR, .lapAvgCadence, .lapAvgSpeed, .lapDistance, .lapTime,
                .lapAvgPowerDelta, .lapNPDelta, .lapAvgHRDelta, .lapAvgCadenceDelta
            ]
        }
    }
    
    /// Category ordering tailored to each dashboard zone so riders find relevant metrics immediately.
    public func orderedCategories(includeDualDeltas: Bool) -> [DataFieldCategory] {
        let base: [DataFieldCategory]
        switch self {
        case .pinned:
            base = [.power, .heartRateAndHRV, .cadenceAndMotion, .seaLevelPower, .homePower, .lapMetrics, .dualSensorDeltas]
        case .rideAnalytics:
            base = [.power, .heartRateAndHRV, .cadenceAndMotion, .dualSensorDeltas, .seaLevelPower, .homePower, .lapMetrics]
        case .lapAnalytics:
            base = [.lapMetrics, .dualSensorDeltas, .power, .heartRateAndHRV, .cadenceAndMotion, .seaLevelPower, .homePower]
        }
        return includeDualDeltas ? base : base.filter { $0 != .dualSensorDeltas }
    }
    
    public var defaultFields: [DataFieldType] {
        switch self {
        case .pinned: return ActivityProfile.defaultPinnedMetrics
        case .rideAnalytics: return ActivityProfile.defaultRideAnalyticsFields
        case .lapAnalytics: return ActivityProfile.defaultLapAnalyticsFields
        }
    }
}

// MARK: - Permanently Pinned Live Metrics Bar

/// Always-visible top telemetry strip displaying glanceable live metrics (e.g., 3s Power, HR, Current Speed, Cadence)
/// with an inline Set A / Set B toggle when two sensor sets are connected and mid-ride add/remove controls.
struct PinnedMetricsBar: View {
    let fields: [DataFieldType]
    let activeRecorder: SessionRecorder
    let recorderA: SessionRecorder
    let recorderB: SessionRecorder
    let deviceNames: String
    let isDual: Bool
    let isWide: Bool
    let altitudeReference: AltitudePowerReference
    let settings: any SettingsProvider
    
    @Binding var selectedSet: ActiveSensorSet
    @Binding var isEditing: Bool
    
    let onOpenPicker: () -> Void
    let onRemove: (DataFieldType) -> Void
    let onMoveLeft: (DataFieldType) -> Void
    let onMoveRight: (DataFieldType) -> Void
    
    private var visibleFields: [DataFieldType] {
        var seen = Set<DataFieldType>()
        var result: [DataFieldType] = []
        for field in fields {
            let resolved = field.resolved(for: altitudeReference)
            guard resolved.isAvailable(recorderA: recorderA, recorderB: recorderB) else { continue }
            if seen.insert(resolved).inserted {
                result.append(resolved)
            }
        }
        return result
    }
    
    var body: some View {
        VStack(spacing: isWide ? 8 : 6) {
            headerRow
            
            if visibleFields.isEmpty {
                emptyPinnedPlaceholder
            } else {
                tilesRow
            }
        }
        .padding(.horizontal, isWide ? 16 : 12)
        .padding(.vertical, isWide ? 10 : 8)
        .background(Color.secondary.opacity(0.05))
        .accessibilityIdentifier("pinned_metrics_bar")
    }
    
    // MARK: - Header Row (Set Toggle + Mid-Ride Customize Controls)
    
    private var headerRow: some View {
        HStack(spacing: 10) {
            if isDual {
                dualSetToggle
            } else {
                singleSetBadge
            }
            
            Text(deviceNames)
                .font(.caption2.weight(.semibold))
                .foregroundColor(.secondary)
                .lineLimit(1)
            
            Spacer(minLength: 8)
            
            if !visibleFields.isEmpty {
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        isEditing.toggle()
                    }
                    WorkoutFeedback.adjustment()
                } label: {
                    Text(isEditing ? "Done" : "Edit")
                        .font(.caption.weight(.bold))
                        .foregroundColor(isEditing ? .white : .secondary)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 30)
                        .background(isEditing ? Color.accentColor : Color.secondary.opacity(0.12))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("pinned_metrics_edit_button")
            }
            
            Button {
                isEditing = false
                onOpenPicker()
            } label: {
                Label(isWide ? "Metrics" : "", systemImage: "plus")
                    .labelStyle(.titleAndIcon)
                    .font(.caption.weight(.bold))
                    .foregroundColor(.accentColor)
                    .padding(.horizontal, isWide ? 10 : 8)
                    .frame(minHeight: 30)
                    .background(Color.accentColor.opacity(0.12))
                    .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add or remove pinned metrics")
            .accessibilityIdentifier("pinned_metrics_customize_button")
        }
    }
    
    private var singleSetBadge: some View {
        HStack(spacing: 5) {
            Image(systemName: selectedSet.iconName)
                .font(.caption.weight(.black))
                .foregroundColor(selectedSet.color)
            Text(selectedSet.rawValue)
                .font(.caption.weight(.black))
                .foregroundColor(selectedSet.color)
        }
    }
    
    private var dualSetToggle: some View {
        HStack(spacing: 3) {
            ForEach(ActiveSensorSet.allCases) { sensorSet in
                let isSelected = selectedSet == sensorSet
                Button {
                    guard selectedSet != sensorSet else { return }
                    withAnimation(.snappy(duration: 0.2)) {
                        selectedSet = sensorSet
                    }
                    WorkoutFeedback.adjustment()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: sensorSet.iconName)
                            .font(.caption2.weight(.bold))
                        Text(sensorSet.rawValue)
                            .font(.caption2.weight(.black))
                    }
                    .foregroundColor(isSelected ? .white : sensorSet.color)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 28)
                    .background(isSelected ? sensorSet.color : sensorSet.color.opacity(0.1))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(sensorSet == .setA ? "sensor_set_toggle_a" : "sensor_set_toggle_b")
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(2)
        .background(Color.primary.opacity(0.05))
        .clipShape(Capsule())
        .accessibilityIdentifier("sensor_set_toggle")
    }
    
    // MARK: - Hero Tiles
    
    @ViewBuilder
    private var tilesRow: some View {
        let count = visibleFields.count
        if isWide && count <= 6 {
            HStack(spacing: 10) {
                ForEach(Array(visibleFields.enumerated()), id: \.element.id) { index, resolvedField in
                    let rawField = rawFieldMatching(resolvedField)
                    pinnedTile(resolvedField: resolvedField, rawField: rawField, index: index, total: count)
                }
            }
        } else {
            let minWidth: CGFloat = isWide ? 160 : 120
            let cols = [GridItem(.adaptive(minimum: minWidth), spacing: isWide ? 10 : 8)]
            LazyVGrid(columns: cols, spacing: isWide ? 10 : 8) {
                ForEach(Array(visibleFields.enumerated()), id: \.element.id) { index, resolvedField in
                    let rawField = rawFieldMatching(resolvedField)
                    pinnedTile(resolvedField: resolvedField, rawField: rawField, index: index, total: count)
                }
            }
        }
    }
    
    private func rawFieldMatching(_ resolvedField: DataFieldType) -> DataFieldType {
        fields.first { $0.resolved(for: altitudeReference) == resolvedField } ?? resolvedField
    }
    
    private func pinnedTile(
        resolvedField: DataFieldType,
        rawField: DataFieldType,
        index: Int,
        total: Int
    ) -> some View {
        let display = liveDisplay(for: resolvedField)
        
        return VStack(alignment: .leading, spacing: isWide ? 3 : 2) {
            HStack(spacing: 4) {
                Text(resolvedField.compactLabel)
                    .font(.caption2.weight(.black))
                    .foregroundColor(.secondary)
                    .textCase(.uppercase)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(display.value)
                    .font(.system(size: isWide ? 34 : 26, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(display.color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                
                if !display.unit.isEmpty {
                    Text(display.unit)
                        .font(.caption.weight(.bold))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
            
            if let subtitle = display.subtitle {
                Text(subtitle)
                    .font(.caption2.weight(.bold))
                    .monospacedDigit()
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, isWide ? 14 : 10)
        .padding(.vertical, isWide ? 10 : 8)
        .background(display.color.opacity(0.09))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(display.color.opacity(isEditing ? 0.55 : 0.22), lineWidth: isEditing ? 1.5 : 1)
        )
        .overlay(alignment: .topTrailing) {
            if isEditing {
                HStack(spacing: 4) {
                    if index > 0 {
                        Button {
                            onMoveLeft(rawField)
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.caption2.weight(.bold))
                                .frame(width: 24, height: 24)
                                .background(Color.systemBackground.opacity(0.95))
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Move \(resolvedField.rawValue) left")
                    }
                    if index < total - 1 {
                        Button {
                            onMoveRight(rawField)
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.bold))
                                .frame(width: 24, height: 24)
                                .background(Color.systemBackground.opacity(0.95))
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Move \(resolvedField.rawValue) right")
                    }
                    Button(role: .destructive) {
                        onRemove(rawField)
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .font(.callout)
                            .foregroundColor(.red)
                            .frame(width: 26, height: 26)
                            .background(Color.systemBackground.opacity(0.95))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(resolvedField.rawValue) from pinned bar")
                }
                .padding(5)
            }
        }
        .contextMenu {
            if index > 0 {
                Button {
                    onMoveLeft(rawField)
                } label: {
                    Label("Move Left", systemImage: "arrow.left")
                }
            }
            if index < total - 1 {
                Button {
                    onMoveRight(rawField)
                } label: {
                    Label("Move Right", systemImage: "arrow.right")
                }
            }
            Button(role: .destructive) {
                onRemove(rawField)
            } label: {
                Label("Remove from Pinned", systemImage: "pin.slash")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(resolvedField.compactLabel)
        .accessibilityValue(
            display.subtitle.map { "\(display.value) \(display.unit), \($0)" }
            ?? (display.unit.isEmpty ? display.value : "\(display.value) \(display.unit)")
        )
    }
    
    private var emptyPinnedPlaceholder: some View {
        Button {
            onOpenPicker()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "plus.circle.fill")
                Text("Add Pinned Live Metrics (HR, 3s Power, Speed…)")
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundColor(.accentColor)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(Color.accentColor.opacity(0.08))
            .cornerRadius(12)
        }
        .buttonStyle(.plain)
    }
    
    // MARK: - Live Value Resolution (with Standby Fallback & Altitude Subtitle)
    
    private func liveDisplay(for field: DataFieldType) -> (value: String, unit: String, color: Color, subtitle: String?) {
        if field.isDualSensorDelta,
           let delta = field.dualDeltaDisplay(
               recorderA: recorderA,
               recorderB: recorderB,
               settings: settings,
               altitudeReference: altitudeReference
           ) {
            return (delta.value, delta.unit, delta.color, nil)
        }
        
        let engine = activeRecorder.engine
        let unit = field.unit(for: settings.unitSystem)
        
        // Provide instantaneous live sensor fallback before first engine tick
        let numericValue: Double? = {
            if let v = field.value(for: engine, settings: settings) {
                return v
            }
            switch field {
            case .currentHR:
                return activeRecorder.hrSource?.heartRate.map(Double.init)
            case .power3s, .currentPower:
                return activeRecorder.powerSource?.cyclingPower.map(Double.init)
            case .slPower3s, .slPower:
                guard let raw = activeRecorder.powerSource?.cyclingPower else { return nil }
                let ratio = DataFieldEngine.getAltitudeRatio(meters: engine.currentAltitude ?? 0)
                return round(Double(raw) / ratio)
            case .homePower3s, .homePower:
                guard let raw = activeRecorder.powerSource?.cyclingPower else { return nil }
                let currentRatio = DataFieldEngine.getAltitudeRatio(meters: engine.currentAltitude ?? 0)
                let homeRatio = DataFieldEngine.getAltitudeRatio(meters: settings.ftpAltitude)
                return round(Double(raw) * (homeRatio / currentRatio))
            case .cadence:
                return activeRecorder.cadenceSource?.cadence.map(Double.init)
            default:
                return nil
            }
        }()
        
        let formatted = numericValue.map { field.format($0, unitSystem: settings.unitSystem) } ?? "--"
        
        // When displaying Home- or Sea-Level-normalized live power at a meaningfully different elevation,
        // show the raw measured watts as a subtle "ACT ...W" subtitle.
        let subtitle: String? = {
            let actualPower: Int?
            switch field {
            case .slPower3s, .homePower3s:
                actualPower = engine.liveStandard.power3s ?? engine.liveStandard.instant ?? activeRecorder.powerSource?.cyclingPower
            case .slPower, .homePower:
                actualPower = engine.liveStandard.instant ?? activeRecorder.powerSource?.cyclingPower
            case .slPower10s, .homePower10s:
                actualPower = engine.liveStandard.power10s
            case .slPower30s, .homePower30s:
                actualPower = engine.liveStandard.power30s
            default:
                actualPower = nil
            }
            let effectiveRef: AltitudePowerReference
            switch field {
            case .slPower, .slPower3s, .slPower10s, .slPower30s:
                effectiveRef = .seaLevel
            case .homePower, .homePower3s, .homePower10s, .homePower30s:
                effectiveRef = .home
            default:
                effectiveRef = altitudeReference
            }
            return AltitudeContextSummary.actualPowerSubtitle(
                actualPower: actualPower,
                currentAltitude: engine.currentAltitude,
                ftpAltitude: settings.ftpAltitude,
                reference: effectiveRef
            )
        }()
        
        return (formatted, unit, field.color, subtitle)
    }
}

// MARK: - Mid-Ride Non-Blocking Metric Picker

/// Sweat-friendly, non-blocking metric customizer presented in a popover (iPad/macOS) or half-sheet (iPhone)
/// while a workout is actively recording. Every toggle persists immediately.
struct LiveMetricPickerView: View {
    let zone: DashboardMetricZone
    let isDual: Bool
    @Binding var fields: [DataFieldType]
    let onCommit: ([DataFieldType]) -> Void
    
    @Environment(\.dismiss) private var dismiss
    @State private var searchText: String = ""
    
    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    
    private var recommendedForZone: [DataFieldType] {
        zone.recommendedFields.filter { field in
            (isDual || !field.isDualSensorDelta) && matchesSearch(field)
        }
    }
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Active selection quick-strip
                if !fields.isEmpty {
                    selectedChipsStrip
                    Divider()
                }
                
                // Search bar
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.secondary)
                    TextField("Search metrics (Power, HR, Speed, Lap, Δ…)", text: $searchText)
                        .textFieldStyle(.plain)
                        .accessibilityIdentifier("live_metric_picker_search")
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color.secondary.opacity(0.08))
                .cornerRadius(10)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                
                List {
                    if trimmedQuery.isEmpty && !recommendedForZone.isEmpty {
                        Section("Recommended for \(zone.shortTitle)") {
                            ForEach(recommendedForZone) { field in
                                metricToggleRow(field)
                            }
                        }
                    }
                    
                    ForEach(zone.orderedCategories(includeDualDeltas: isDual)) { category in
                        let matching = category.fields.filter { matchesSearch($0) }
                        if !matching.isEmpty {
                            Section(category.rawValue) {
                                ForEach(matching) { field in
                                    metricToggleRow(field)
                                }
                            }
                        }
                    }
                }
                .listStyle(.plain)
            }
            .navigationTitle(zone.rawValue)
            .inlineNavigationBarTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Reset") {
                        let defaults = zone.defaultFields
                        fields = defaults
                        onCommit(defaults)
                        WorkoutFeedback.adjustment()
                    }
                    .accessibilityIdentifier("live_metric_picker_reset")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .accessibilityIdentifier("live_metric_picker_done")
                }
            }
        }
        .accessibilityIdentifier("live_metric_picker")
    }
    
    private var selectedChipsStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(fields) { field in
                    Button {
                        toggleField(field)
                    } label: {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(field.color)
                                .frame(width: 6, height: 6)
                            Text(field.compactLabel)
                                .font(.caption.weight(.semibold))
                                .foregroundColor(.primary)
                            Image(systemName: "xmark")
                                .font(.system(size: 9, weight: .bold))
                                .foregroundColor(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .frame(minHeight: 32)
                        .background(field.color.opacity(0.12))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(field.rawValue)")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(Color.secondary.opacity(0.04))
    }
    
    private func metricToggleRow(_ field: DataFieldType) -> some View {
        let isIncluded = fields.contains(field)
        return Button {
            toggleField(field)
        } label: {
            HStack(spacing: 10) {
                Circle()
                    .fill(field.color)
                    .frame(width: 9, height: 9)
                VStack(alignment: .leading, spacing: 1) {
                    Text(field.rawValue)
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(.primary)
                    if field.isDualSensorDelta {
                        Text("Derived Set A − Set B average")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
                Spacer()
                Image(systemName: isIncluded ? "checkmark.circle.fill" : "plus.circle")
                    .font(.title3)
                    .foregroundColor(isIncluded ? .accentColor : .secondary)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isIncluded ? [.isButton, .isSelected] : .isButton)
    }
    
    private func matchesSearch(_ field: DataFieldType) -> Bool {
        guard !trimmedQuery.isEmpty else { return true }
        return field.rawValue.localizedCaseInsensitiveContains(trimmedQuery)
            || field.compactLabel.localizedCaseInsensitiveContains(trimmedQuery)
            || field.category.rawValue.localizedCaseInsensitiveContains(trimmedQuery)
    }
    
    private func toggleField(_ field: DataFieldType) {
        var updated = fields
        if let idx = updated.firstIndex(of: field) {
            updated.remove(at: idx)
        } else {
            updated.append(field)
        }
        fields = updated
        onCommit(updated)
        WorkoutFeedback.adjustment()
    }
}
