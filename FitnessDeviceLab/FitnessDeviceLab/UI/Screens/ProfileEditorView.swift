import SwiftUI

/// Modal manager for browsing, creating, duplicating, deleting, and editing customizable `ActivityProfile`s.
struct ActivityProfilesManagerView: View {
    @Bindable var repository: ActivityProfileRepository
    @Binding var selectedProfile: ActivityProfile
    @Environment(\.dismiss) private var dismiss
    
    @State private var editingNewProfile: ActivityProfile? = nil
    @State private var showingResetConfirmation = false
    
    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(repository.profiles) { profile in
                        NavigationLink {
                            ProfileEditorView(profile: profile, isNew: false) { updated in
                                repository.update(updated)
                                if selectedProfile.id == updated.id {
                                    selectedProfile = updated
                                }
                            }
                        } label: {
                            profileRow(profile)
                        }
                        .contextMenu {
                            Button {
                                selectedProfile = profile
                            } label: {
                                Label("Set as Active", systemImage: "checkmark.circle")
                            }
                            
                            Button {
                                _ = repository.duplicate(profile)
                            } label: {
                                Label("Duplicate", systemImage: "plus.square.on.square")
                            }
                            
                            if repository.profiles.count > 1 {
                                Button(role: .destructive) {
                                    deleteProfile(profile)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .onDelete { offsets in
                        for index in offsets {
                            guard repository.profiles.indices.contains(index) else { continue }
                            deleteProfile(repository.profiles[index])
                        }
                    }
                } header: {
                    Text("Profiles")
                } footer: {
                    Text("Tap a profile to customize its data pages, metrics, and graphs.")
                }
            }
            .navigationTitle("Activity Profiles")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .accessibilityIdentifier("profiles_manager_done_button")
                }
                
                ToolbarItemGroup(placement: .primaryAction) {
                    Menu {
                        Button(role: .destructive) {
                            showingResetConfirmation = true
                        } label: {
                            Label("Reset to Defaults", systemImage: "arrow.counterclockwise")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("More profile actions")
                    
                    Button {
                        editingNewProfile = ActivityProfile(
                            name: "Custom Profile",
                            iconName: "bolt.fill",
                            colorName: "orange",
                            pinnedMetrics: ActivityProfile.defaultPinnedMetrics,
                            rideAnalyticsFields: ActivityProfile.defaultRideAnalyticsFields,
                            lapAnalyticsFields: ActivityProfile.defaultLapAnalyticsFields,
                            pages: [],
                            graphs: [.workout]
                        )
                    } label: {
                        Label("New Profile", systemImage: "plus")
                    }
                    .accessibilityIdentifier("add_profile_button")
                }
            }
            .sheet(item: $editingNewProfile) { draft in
                NavigationStack {
                    ProfileEditorView(profile: draft, isNew: true) { created in
                        repository.add(created)
                        selectedProfile = created
                        editingNewProfile = nil
                    }
                }
            }
            .confirmationDialog(
                "Reset Activity Profiles?",
                isPresented: $showingResetConfirmation,
                titleVisibility: .visible
            ) {
                Button("Reset to Defaults", role: .destructive) {
                    repository.resetToDefaults()
                    if let first = repository.profiles.first {
                        selectedProfile = first
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This replaces custom profiles with the built-in Cycling and DFA Analysis layouts.")
            }
        }
    }
    
    private func profileRow(_ profile: ActivityProfile) -> some View {
        let isActive = profile.id == selectedProfile.id
        
        return HStack(spacing: 12) {
            Image(systemName: profile.iconName)
                .font(.headline)
                .foregroundColor(.white)
                .frame(width: 36, height: 36)
                .background(Circle().fill(profile.color))
            
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(profile.name)
                        .font(.headline)
                    if isActive {
                        Text("ACTIVE")
                            .font(.caption2.weight(.black))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(profile.color.opacity(0.15))
                            .foregroundColor(profile.color)
                            .cornerRadius(4)
                    }
                }
                Text("\(profile.pinnedMetrics.count) pinned • \(profile.rideAnalyticsFields.count) ride • \(profile.lapAnalyticsFields.count) lap")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
        }
        .padding(.vertical, 2)
    }
    
    private func deleteProfile(_ profile: ActivityProfile) {
        let deleted = repository.delete(profile)
        guard deleted else { return }
        if selectedProfile.id == profile.id, let fallback = repository.profiles.first {
            selectedProfile = fallback
        }
    }
}

/// Detail editor for customizing a single `ActivityProfile` (name, icon, color, graphs, and data pages).
struct ProfileEditorView: View {
    @State private var draft: ActivityProfile
    let isNew: Bool
    let onSave: (ActivityProfile) -> Void
    @Environment(\.dismiss) private var dismiss
    
    init(profile: ActivityProfile, isNew: Bool, onSave: @escaping (ActivityProfile) -> Void) {
        _draft = State(initialValue: profile)
        self.isNew = isNew
        self.onSave = onSave
    }
    
    private var canSave: Bool {
        !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        (!draft.pinnedMetrics.isEmpty || !draft.rideAnalyticsFields.isEmpty || !draft.lapAnalyticsFields.isEmpty)
    }
    
    var body: some View {
        Form {
            Section("Identity") {
                TextField("Profile Name", text: $draft.name)
                    .accessibilityIdentifier("profile_name_field")
                
                VStack(alignment: .leading, spacing: 8) {
                    Text("Accent Color")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(ActivityProfile.colorPalette, id: \.self) { colorName in
                                let swatchColor = ActivityProfile.color(for: colorName)
                                let isSelected = draft.colorName.lowercased() == colorName
                                Button {
                                    draft.colorName = colorName
                                } label: {
                                    Circle()
                                        .fill(swatchColor)
                                        .frame(width: 30, height: 30)
                                        .overlay(
                                            Circle()
                                                .stroke(Color.primary, lineWidth: isSelected ? 3 : 0)
                                                .padding(-3)
                                        )
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("\(colorName) color")
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                
                VStack(alignment: .leading, spacing: 8) {
                    Text("Icon")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(ActivityProfile.iconOptions, id: \.self) { iconName in
                                let isSelected = draft.iconName == iconName
                                Button {
                                    draft.iconName = iconName
                                } label: {
                                    Image(systemName: iconName)
                                        .font(.headline)
                                        .foregroundColor(isSelected ? .white : draft.color)
                                        .frame(width: 38, height: 38)
                                        .background(
                                            Circle().fill(isSelected ? draft.color : draft.color.opacity(0.12))
                                        )
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(iconName)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            
            Section("Dashboard Graphs") {
                Toggle("Workout / Power Overlay Graph", isOn: graphBinding(for: .workout))
                Toggle("DFA a1 Real-Time Graph", isOn: graphBinding(for: .dfaAlpha1))
            }
            
            Section {
                NavigationLink {
                    DataPageFieldsEditorView(
                        pageTitle: DashboardMetricZone.pinned.rawValue,
                        fields: $draft.pinnedMetrics
                    )
                } label: {
                    metricZoneRow(
                        title: "Pinned Live Metrics",
                        subtitle: "Always visible at the top (HR, 3s Power, Speed…)",
                        count: draft.pinnedMetrics.count,
                        icon: "pin.fill"
                    )
                }
                
                NavigationLink {
                    DataPageFieldsEditorView(
                        pageTitle: DashboardMetricZone.rideAnalytics.rawValue,
                        fields: $draft.rideAnalyticsFields
                    )
                } label: {
                    metricZoneRow(
                        title: "Ride Analytics & Averages",
                        subtitle: "Session totals, averages, and optional A−B deltas",
                        count: draft.rideAnalyticsFields.count,
                        icon: "chart.bar.fill"
                    )
                }
                
                NavigationLink {
                    DataPageFieldsEditorView(
                        pageTitle: DashboardMetricZone.lapAnalytics.rawValue,
                        fields: $draft.lapAnalyticsFields
                    )
                } label: {
                    metricZoneRow(
                        title: "Lap Analytics & Averages",
                        subtitle: "Current lap averages, pacing, and optional A−B deltas",
                        count: draft.lapAnalyticsFields.count,
                        icon: "flag.checkered"
                    )
                }
            } header: {
                Text("Dashboard Metrics")
            } footer: {
                Text("You can also add, remove, and reorder metrics directly while riding; changes save automatically to the active profile.")
            }
        }
        .navigationTitle(isNew ? "New Profile" : "Edit Profile")
        .toolbar {
            if isNew {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    var finalized = draft
                    finalized.name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    onSave(finalized)
                    dismiss()
                }
                .disabled(!canSave)
                .accessibilityIdentifier("save_profile_button")
            }
        }
    }
    
    private func metricZoneRow(title: String, subtitle: String, count: Int, icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline.weight(.bold))
                .foregroundColor(draft.color)
                .frame(width: 28, height: 28)
                .background(draft.color.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(subtitle)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            
            Spacer(minLength: 4)
            
            Text("\(count)")
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .foregroundColor(draft.color)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(draft.color.opacity(0.12))
                .clipShape(Capsule())
        }
        .padding(.vertical, 2)
    }
    
    private func graphBinding(for graph: GraphType) -> Binding<Bool> {
        Binding(
            get: { draft.graphs.contains(graph) },
            set: { enabled in
                if enabled {
                    if !draft.graphs.contains(graph) {
                        draft.graphs.append(graph)
                    }
                } else {
                    draft.graphs.removeAll { $0 == graph }
                }
            }
        )
    }
}

/// Reorders, removes, and adds `DataFieldType` metrics on a single `DataPage`.
struct DataPageFieldsEditorView: View {
    let pageTitle: String
    @Binding var fields: [DataFieldType]
    @State private var searchText: String = ""
    
    var body: some View {
        List {
            Section {
                if fields.isEmpty {
                    Text("No fields selected. Pick metrics below.")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(Array(fields.enumerated()), id: \.offset) { index, field in
                        HStack(spacing: 10) {
                            Text("\(index + 1).")
                                .font(.caption.monospacedDigit())
                                .foregroundColor(.secondary)
                                .frame(width: 24, alignment: .trailing)
                            Text(field.rawValue)
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            
                            // Compact reorder/remove controls so macOS and iOS users both have zero-friction editing
                            if index > 0 {
                                Button {
                                    fields.swapAt(index, index - 1)
                                } label: {
                                    Image(systemName: "arrow.up")
                                        .font(.caption)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Move \(field.rawValue) up")
                            }
                            
                            if index < fields.count - 1 {
                                Button {
                                    fields.swapAt(index, index + 1)
                                } label: {
                                    Image(systemName: "arrow.down")
                                        .font(.caption)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Move \(field.rawValue) down")
                            }
                            
                            Button(role: .destructive) {
                                fields.remove(at: index)
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundColor(.red)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove \(field.rawValue)")
                        }
                    }
                    .onMove { source, destination in
                        fields.move(fromOffsets: source, toOffset: destination)
                    }
                    .onDelete { offsets in
                        fields.remove(atOffsets: offsets)
                    }
                }
            } header: {
                Text("Selected Fields (\(fields.count))")
            }
            
            Section("Filter Metrics") {
                TextField("Search metrics (e.g. Sea Level, DFA, NP)...", text: $searchText)
            }
            
            ForEach(DataFieldCategory.allCases) { category in
                let matching = filteredFields(in: category)
                if !matching.isEmpty {
                    Section(category.rawValue) {
                        ForEach(matching) { field in
                            let isIncluded = fields.contains(field)
                            Button {
                                toggleField(field)
                            } label: {
                                HStack {
                                    Text(field.rawValue)
                                        .foregroundColor(.primary)
                                    Spacer()
                                    if isIncluded {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundColor(.blue)
                                    } else {
                                        Image(systemName: "plus.circle")
                                            .foregroundColor(.secondary)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .navigationTitle(pageTitle)
    }
    
    private func filteredFields(in category: DataFieldCategory) -> [DataFieldType] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return category.fields }
        return category.fields.filter { $0.rawValue.localizedCaseInsensitiveContains(trimmed) }
    }
    
    private func toggleField(_ field: DataFieldType) {
        if let existingIndex = fields.firstIndex(of: field) {
            fields.remove(at: existingIndex)
        } else {
            fields.append(field)
        }
    }
}
