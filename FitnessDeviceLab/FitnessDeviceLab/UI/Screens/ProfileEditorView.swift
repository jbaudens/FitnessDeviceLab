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
                            pages: [
                                DataPage(
                                    title: "Main",
                                    fields: [.power3s, .slPower3s, .currentHR, .cadence, .avgPower, .normalizedPower]
                                )
                            ],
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
        let fieldCount = profile.pages.reduce(0) { $0 + $1.fields.count }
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
                Text("\(profile.pages.count) \(profile.pages.count == 1 ? "page" : "pages") • \(fieldCount) fields")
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
        !draft.pages.isEmpty &&
        draft.pages.allSatisfy { !$0.fields.isEmpty }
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
                ForEach($draft.pages) { $page in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            TextField("Page Title", text: $page.title)
                                .font(.headline)
                            Spacer()
                            if draft.pages.count > 1 {
                                Button(role: .destructive) {
                                    draft.pages.removeAll { $0.id == page.id }
                                } label: {
                                    Image(systemName: "trash")
                                        .foregroundColor(.red)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Delete page \(page.title)")
                            }
                        }
                        
                        NavigationLink {
                            DataPageFieldsEditorView(pageTitle: page.title.isEmpty ? "Data Page" : page.title, fields: $page.fields)
                        } label: {
                            HStack {
                                Text("\(page.fields.count) \(page.fields.count == 1 ? "field" : "fields")")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                                Spacer()
                                Text("Configure Fields")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(draft.color)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                
                Button {
                    let pageNumber = draft.pages.count + 1
                    draft.pages.append(
                        DataPage(
                            title: "Page \(pageNumber)",
                            fields: [.power3s, .currentHR, .cadence, .avgPower]
                        )
                    )
                } label: {
                    Label("Add Data Page", systemImage: "plus.circle.fill")
                }
                .accessibilityIdentifier("add_data_page_button")
            } header: {
                Text("Data Pages (\(draft.pages.count))")
            } footer: {
                Text("Each page must have at least one metric field.")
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
