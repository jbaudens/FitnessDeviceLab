import SwiftUI

/// Live and historical CoreBluetooth diagnostic log viewer with 1-tap AirDrop / Files export.
struct BLEDiagnosticsView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case live = "Live Traffic"
        case files = "Saved Sessions"
        var id: String { rawValue }
    }
    
    var logger: BLEDiagnosticsLogger = .shared
    @Environment(\.dismiss) private var dismiss
    
    @State private var selectedTab: Tab = .live
    @State private var selectedCategory: BLELogCategory? = nil
    @State private var searchText: String = ""
    @State private var savedFiles: [BLELogFileInfo] = []
    @State private var activeFileURL: URL? = nil
    @State private var showingDeleteOlderConfirmation = false
    
    private var filteredEntries: [BLELogEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return logger.recentEntries.reversed().filter { entry in
            if let selectedCategory, entry.category != selectedCategory {
                return false
            }
            if !query.isEmpty {
                return entry.device.localizedCaseInsensitiveContains(query)
                    || entry.message.localizedCaseInsensitiveContains(query)
                    || (entry.rawHex?.localizedCaseInsensitiveContains(query) ?? false)
                    || entry.category.rawValue.localizedCaseInsensitiveContains(query)
            }
            return true
        }
    }
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Header status & tab switcher
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 8, height: 8)
                        Text("Always-On BLE Capture • \(logger.totalLoggedCount) events this session")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.secondary)
                        Spacer()
                        Text("Documents/BLELogs")
                            .font(.caption2.monospaced())
                            .foregroundColor(.secondary)
                    }
                    
                    Picker("Diagnostics View", selection: $selectedTab) {
                        ForEach(Tab.allCases) { tab in
                            Text(tab.rawValue).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
                .padding(.horizontal)
                .padding(.vertical, 10)
                .background(Color.secondary.opacity(0.05))
                
                Divider()
                
                if selectedTab == .live {
                    liveTrafficView
                } else {
                    savedFilesView
                }
            }
            .navigationTitle("BLE Diagnostics")
            .inlineNavigationBarTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .accessibilityIdentifier("ble_diagnostics_done_button")
                }
                
                ToolbarItemGroup(placement: .primaryAction) {
                    if let activeFileURL {
                        ShareLink(item: activeFileURL) {
                            Label("Share Log", systemImage: "square.and.arrow.up")
                        }
                        .accessibilityIdentifier("ble_diagnostics_share_button")
                    }
                    
                    Button {
                        Task { await refreshFiles() }
                    } label: {
                        Label("Flush & Refresh", systemImage: "arrow.clockwise")
                    }
                    .accessibilityLabel("Flush and refresh logs")
                }
            }
            .task {
                await refreshFiles()
            }
            .onChange(of: selectedTab) { _, _ in
                Task { await refreshFiles() }
            }
            .confirmationDialog(
                "Delete Older BLE Logs?",
                isPresented: $showingDeleteOlderConfirmation,
                titleVisibility: .visible
            ) {
                Button("Delete Older Logs", role: .destructive) {
                    Task {
                        await logger.deleteOlderLogs()
                        await refreshFiles()
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes previous session log files while keeping the current session log.")
            }
        }
    }
    
    // MARK: - Live Traffic View
    
    private var liveTrafficView: some View {
        VStack(spacing: 0) {
            // Search & category filter bar
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.secondary)
                    TextField("Filter by device, UUID (2A63, 2A66), or error…", text: $searchText)
                        .textFieldStyle(.plain)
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
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color.secondary.opacity(0.08))
                .cornerRadius(8)
                
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        filterChip(title: "All", isSelected: selectedCategory == nil, color: .accentColor) {
                            selectedCategory = nil
                        }
                        ForEach(BLELogCategory.allCases) { category in
                            filterChip(
                                title: category.rawValue,
                                isSelected: selectedCategory == category,
                                color: color(for: category)
                            ) {
                                selectedCategory = (selectedCategory == category) ? nil : category
                            }
                        }
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            
            Divider()
            
            if filteredEntries.isEmpty {
                ContentUnavailableView(
                    "No BLE Traffic Yet",
                    systemImage: "antenna.radiowaves.left.and.right",
                    description: Text("Start scanning or connect a sensor on the Devices tab. All traffic is automatically written to disk.")
                )
            } else {
                List(filteredEntries) { entry in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(entry.category.rawValue)
                                .font(.system(size: 10, weight: .black, design: .monospaced))
                                .foregroundColor(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(color(for: entry.category))
                                .cornerRadius(4)
                            
                            Text(entry.device)
                                .font(.caption.weight(.bold))
                                .lineLimit(1)
                            
                            Spacer(minLength: 4)
                            
                            Text(shortTime(entry.timestamp))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(.secondary)
                        }
                        
                        Text(entry.message)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(.primary)
                            .textSelection(.enabled)
                        
                        if let hex = entry.rawHex {
                            Text("hex: \(hex)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(.secondary)
                                .textSelection(.enabled)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .listStyle(.plain)
            }
        }
    }
    
    // MARK: - Saved Files View
    
    private var savedFilesView: some View {
        List {
            Section {
                if savedFiles.isEmpty {
                    Text("No saved session logs yet.")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(savedFiles) { file in
                        HStack(spacing: 12) {
                            NavigationLink {
                                BLELogFileDetailView(file: file, logger: logger)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(file.filename)
                                            .font(.subheadline.monospaced().weight(.semibold))
                                            .lineLimit(1)
                                        if file.isCurrentSession {
                                            Text("CURRENT")
                                                .font(.caption2.weight(.black))
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(Color.green.opacity(0.18))
                                                .foregroundColor(.green)
                                                .cornerRadius(4)
                                        }
                                    }
                                    Text("\(file.createdAt.formatted(date: .abbreviated, time: .shortened)) • \(file.formattedSize)")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                            
                            ShareLink(item: file.url) {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.callout)
                                    .frame(minWidth: 36, minHeight: 36)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Share \(file.filename)")
                        }
                    }
                }
            } header: {
                Text("Persisted Logs (Rolling 15 sessions / 50 MB max)")
            } footer: {
                Text("Logs are also directly accessible in the Files app under On My iPad → FitnessDeviceLab → BLELogs.")
            }
            
            if savedFiles.contains(where: { !$0.isCurrentSession }) {
                Section {
                    Button(role: .destructive) {
                        showingDeleteOlderConfirmation = true
                    } label: {
                        Label("Delete Older Session Logs", systemImage: "trash")
                    }
                }
            }
        }
        .adaptiveListStyle()
    }
    
    // MARK: - Helpers
    
    private func refreshFiles() async {
        activeFileURL = await logger.flushNow()
        savedFiles = await logger.listLogFiles()
    }
    
    private func filterChip(title: String, isSelected: Bool, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption2.weight(.bold))
                .foregroundColor(isSelected ? .white : color)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(isSelected ? color : color.opacity(0.12))
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
    
    private func color(for category: BLELogCategory) -> Color {
        switch category {
        case .central: return .indigo
        case .discovery: return .teal
        case .connection: return .blue
        case .rx: return .green
        case .tx: return .orange
        case .error: return .red
        }
    }
    
    private func shortTime(_ date: Date) -> String {
        date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(.twoDigits).secondFraction(.fractional(3)))
    }
}

private struct BLELogFileDetailView: View {
    let file: BLELogFileInfo
    let logger: BLEDiagnosticsLogger
    
    @State private var text: String = ""
    @State private var isLoading = true
    
    var body: some View {
        Group {
            if isLoading {
                ProgressView("Loading log…")
            } else {
                ScrollView {
                    Text(text.isEmpty ? "(Empty log file)" : text)
                        .font(.system(size: 11, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .textSelection(.enabled)
                }
            }
        }
        .navigationTitle(file.filename)
        .inlineNavigationBarTitle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ShareLink(item: file.url) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            }
        }
        .task {
            text = await logger.readLogText(url: file.url)
            isLoading = false
        }
    }
}
