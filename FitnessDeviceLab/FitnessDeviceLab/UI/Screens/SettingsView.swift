import SwiftUI

struct SettingsView: View {
    @State private var viewModel: SettingsViewModel
    @State private var showingResetConfirmation = false
    @State private var showingBLEDiagnostics = false
    @FocusState private var isNumericFieldFocused: Bool
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    
    init(settings: SettingsManager) {
        _viewModel = State(initialValue: SettingsViewModel(settings: settings))
    }
    
    var body: some View {
        @Bindable var vm = viewModel
        
        Group {
            if horizontalSizeClass == .regular {
                // iPad / Mac: Two-column layout
                HStack(alignment: .top, spacing: 0) {
                    ScrollView {
                        VStack(spacing: 24) {
                            profileSection(vm: viewModel)
                            preferencesSection(vm: viewModel)
                            environmentSection(vm: viewModel)
                            intervalsSection(vm: viewModel)
                            aiAssistantSection(vm: viewModel)
                            diagnosticsSection
                            
                            Button(role: .destructive) {
                                showingResetConfirmation = true
                            } label: {
                                Text("Reset to Defaults")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .padding(.top, 12)
                            .accessibilityIdentifier("settings_reset_button")
                        }
                        .padding(24)
                        .frame(maxWidth: 500)
                    }
                    
                    Divider()
                    
                    ScrollView {
                        VStack(spacing: 24) {
                            zoneTable(title: "Power Zones (Coggan)", ftp: viewModel.settings.userFTP, lthr: nil)
                            zoneTable(title: "Heart Rate Zones (LTHR)", ftp: nil, lthr: viewModel.settings.userLTHR)
                        }
                        .padding(24)
                    }
                    .background(Color.secondary.opacity(0.05))
                }
            } else {
                // iPhone: Standard single-column list
                List {
                    Section {
                        profileRows(vm: viewModel)
                    } header: {
                        Text("Physical Profile")
                    } footer: {
                        if viewModel.settings.userWeight > 0 {
                            Text("Current Power-to-Weight Ratio: \(String(format: "%.2f", viewModel.settings.userFTP / viewModel.settings.userWeight)) W/kg")
                        }
                    }
                    
                    Section {
                        preferencesRows(vm: viewModel)
                    } header: {
                        Text("Workout Preferences")
                    }
                    
                    Section {
                        environmentRows(vm: viewModel)
                    } header: {
                        Text("Environmental Conditions")
                    }
                    
                    Section {
                        intervalsRows(vm: viewModel)
                    } header: {
                        Text("Intervals.icu")
                    } footer: {
                        Text("Find your personal API key at intervals.icu → Settings → Developer Settings. Leave Athlete ID as 0 for your own account.")
                    }
                    
                    Section {
                        aiAssistantRows(vm: viewModel)
                    } header: {
                        Text("AI Assistant")
                    }
                    
                    Section {
                        Button {
                            showingBLEDiagnostics = true
                        } label: {
                            Label("BLE Traffic & Diagnostics Logs", systemImage: "doc.text.magnifyingglass")
                        }
                        .accessibilityIdentifier("settings_ble_diagnostics_button")
                    } header: {
                        Text("Diagnostics")
                    } footer: {
                        Text("Always-on CoreBluetooth capture with automatic 15-session / 50 MB rotation. Share logs to troubleshoot sensors.")
                    }
                    
                    Section {
                        NavigationLink("View Power Zones") {
                            ScrollView {
                                zoneTable(title: "Power Zones (Coggan)", ftp: viewModel.settings.userFTP, lthr: nil)
                                    .padding()
                            }
                            .navigationTitle("Power Zones")
                        }
                        NavigationLink("View HR Zones") {
                            ScrollView {
                                zoneTable(title: "Heart Rate Zones (LTHR)", ftp: nil, lthr: viewModel.settings.userLTHR)
                                    .padding()
                            }
                            .navigationTitle("HR Zones")
                        }
                    } header: {
                        Text("Zones")
                    }
                    
                    Section {
                        Button(role: .destructive) {
                            showingResetConfirmation = true
                        } label: {
                            Text("Reset All Settings")
                        }
                        .accessibilityIdentifier("settings_reset_button")
                    }
                }
            }
        }
        .navigationTitle("Settings")
        #if os(iOS)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    isNumericFieldFocused = false
                }
                .fontWeight(.semibold)
            }
        }
        #endif
        .sheet(isPresented: $showingBLEDiagnostics) {
            BLEDiagnosticsView()
        }
        .confirmationDialog("Reset All Settings?", isPresented: $showingResetConfirmation, titleVisibility: .visible) {
            Button("Reset to Defaults", role: .destructive) {
                viewModel.resetToDefaults()
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This will restore all profile and environment settings to their default values.")
        }
    }
    
    // MARK: - Sections
    
    @ViewBuilder
    private func profileSection(vm: SettingsViewModel) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            headerLabel("Physical Profile", icon: "person.fill")
            VStack(spacing: 12) {
                profileRows(vm: vm)
            }
            .padding()
            .background(Color.secondary.opacity(0.05))
            .cornerRadius(12)
            
            if vm.settings.userWeight > 0 {
                HStack {
                    Text("Power-to-Weight Ratio")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    Text("\(String(format: "%.2f", vm.settings.userFTP / vm.settings.userWeight)) W/kg")
                        .font(.caption.bold())
                }
                .padding(.horizontal, 4)
            }
        }
    }
    
    @ViewBuilder
    private func preferencesSection(vm: SettingsViewModel) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            headerLabel("Workout Preferences", icon: "slider.horizontal.3")
            VStack(spacing: 12) {
                preferencesRows(vm: vm)
            }
            .padding()
            .background(Color.secondary.opacity(0.05))
            .cornerRadius(12)
        }
    }
    
    @ViewBuilder
    private func preferencesRows(vm: SettingsViewModel) -> some View {
        @Bindable var settings = vm.settings
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Units")
                    .font(.subheadline.weight(.medium))
                Text("Speed, distance, altitude & weight")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Picker("Units", selection: $settings.unitSystem) {
                ForEach(UnitSystem.allCases) { unit in
                    Text(unit.rawValue).tag(unit)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 170)
            .labelsHidden()
            .accessibilityIdentifier("settings_unit_system_picker")
        }
        Divider()
        Toggle(isOn: $settings.audioCuesEnabled) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Interval Audio Cues")
                    .font(.subheadline.weight(.medium))
                Text("3-2-1 countdown & step transition tones")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
        Divider()
        Toggle(isOn: $settings.autoStartOnPedaling) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Auto-Start on Pedaling")
                    .font(.subheadline.weight(.medium))
                Text("Begin recording automatically when power or cadence is detected")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
        Divider()
        Toggle(isOn: $settings.scaleErgToAltitude) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Scale ERG to Local Altitude")
                    .font(.subheadline.weight(.medium))
                Text("Adjust structured ERG power targets using your altitude-adjusted local FTP")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
        .accessibilityIdentifier("settings_scale_erg_altitude_toggle")
        Divider()
        Toggle(isOn: $settings.powerMatchEnabled) {
            VStack(alignment: .leading, spacing: 2) {
                Text("PowerMatch (External Power Meter)")
                    .font(.subheadline.weight(.medium))
                Text("Adjust smart trainer ERG offset to match your Set A external power meter")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
        .accessibilityIdentifier("settings_powermatch_toggle")
    }
    
    @ViewBuilder
    private func environmentSection(vm: SettingsViewModel) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            headerLabel("Environment", icon: "mountain.2.fill")
            VStack(spacing: 12) {
                environmentRows(vm: vm)
            }
            .padding()
            .background(Color.secondary.opacity(0.05))
            .cornerRadius(12)
        }
    }
    
    @ViewBuilder
    private func intervalsSection(vm: SettingsViewModel) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            headerLabel("Intervals.icu", icon: "calendar.badge.clock")
            VStack(spacing: 12) {
                intervalsRows(vm: vm)
            }
            .padding()
            .background(Color.secondary.opacity(0.05))
            .cornerRadius(12)
            Text("Find your personal API key at intervals.icu → Settings → Developer Settings. Leave Athlete ID as 0 for your own account.")
                .font(.caption2)
                .foregroundColor(.secondary)
                .padding(.horizontal, 4)
        }
    }
    
    @ViewBuilder
    private func aiAssistantSection(vm: SettingsViewModel) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            headerLabel("AI Assistant", icon: "sparkles")
            VStack(spacing: 12) {
                aiAssistantRows(vm: vm)
            }
            .padding()
            .background(Color.secondary.opacity(0.05))
            .cornerRadius(12)
        }
    }
    
    @ViewBuilder
    private var diagnosticsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            headerLabel("Diagnostics", icon: "doc.text.magnifyingglass")
            VStack(alignment: .leading, spacing: 10) {
                Text("CoreBluetooth traffic is captured automatically to rotating session logs so real hardware issues can be diagnosed without Xcode.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Button {
                    showingBLEDiagnostics = true
                } label: {
                    Label("Open BLE Diagnostics & Logs", systemImage: "waveform.path.ecg")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("settings_ble_diagnostics_button")
            }
            .padding()
            .background(Color.secondary.opacity(0.05))
            .cornerRadius(12)
        }
    }
    
    // MARK: - Row Reusable Parts
    
    @ViewBuilder
    private func profileRows(vm: SettingsViewModel) -> some View {
        @Bindable var settings = vm.settings
        let isImperial = settings.unitSystem == .imperial
        stepperInputRow(title: "FTP", subtitle: "Functional Threshold Power", value: $settings.userFTP, unit: "W", range: 50...600, step: 1)
        Divider()
        stepperInputRow(
            title: "Weight",
            subtitle: "Body weight for physics",
            value: isImperial ? weightLbsBinding($settings.userWeight) : $settings.userWeight,
            unit: isImperial ? "lbs" : "kg",
            range: isImperial ? 66...440 : 30...200,
            step: isImperial ? 0.5 : 0.1
        )
        Divider()
        stepperInputRow(title: "LTHR", subtitle: "Lactate Threshold HR", value: intBinding($settings.userLTHR), unit: "BPM", range: 80...220, step: 1)
        Divider()
        stepperInputRow(title: "Max HR", subtitle: "Your absolute maximum HR", value: intBinding($settings.maxHR), unit: "BPM", range: 100...240, step: 1)
    }
    
    @ViewBuilder
    private func environmentRows(vm: SettingsViewModel) -> some View {
        @Bindable var settings = vm.settings
        @Bindable var viewModel = vm
        let isImperial = settings.unitSystem == .imperial
        stepperInputRow(
            title: "Training Alt.",
            subtitle: "Elevation where FTP was set",
            value: isImperial ? altitudeFeetBinding($settings.ftpAltitude) : $settings.ftpAltitude,
            unit: isImperial ? "ft" : "m",
            range: isImperial ? 0...13000 : 0...4000,
            step: isImperial ? 50 : 10
        )
        Divider()
        Toggle("Manual Altitude Override", isOn: $viewModel.useAltitudeOverride)
            .font(.subheadline.weight(.medium))
            .accessibilityIdentifier("settings_altitude_override_toggle")
            .onChange(of: viewModel.useAltitudeOverride) { _, newValue in
                viewModel.updateAltitudeOverrideToggle(newValue)
            }
        
        if viewModel.useAltitudeOverride {
            stepperInputRow(
                title: "Fixed Alt.",
                subtitle: "Forced elevation value",
                value: isImperial ? optionalAltitudeFeetBinding($settings.altitudeOverride) : altitudeBinding($settings.altitudeOverride),
                unit: isImperial ? "ft" : "m",
                range: isImperial ? 0...16000 : 0...5000,
                step: isImperial ? 50 : 10
            )
            .padding(.leading, 12)
        }
    }
    
    @ViewBuilder
    private func intervalsRows(vm: SettingsViewModel) -> some View {
        @Bindable var settings = vm.settings
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("API Key")
                    .font(.subheadline.weight(.medium))
                Text("Sync planned workouts & upload rides")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            Spacer()
            SecureField("Intervals.icu API Key", text: Binding(
                get: { settings.intervalsApiKey ?? "" },
                set: {
                    settings.setIntervalsApiKey($0.isEmpty ? nil : $0)
                    vm.intervalsConnectionStatus = .idle
                }
            ))
            .textFieldStyle(.roundedBorder)
            .frame(width: 200)
            .accessibilityIdentifier("settings_intervals_api_key_field")
        }
        Divider()
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Athlete ID")
                    .font(.subheadline.weight(.medium))
                Text("Use 0 for your own account (or i12345)")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            Spacer()
            TextField("0", text: Binding(
                get: { settings.intervalsAthleteID },
                set: {
                    settings.setIntervalsAthleteID($0)
                    vm.intervalsConnectionStatus = .idle
                }
            ))
            .textFieldStyle(.roundedBorder)
            .frame(width: 120)
            .multilineTextAlignment(.trailing)
            .accessibilityIdentifier("settings_intervals_athlete_id_field")
        }
        Divider()
        HStack(spacing: 12) {
            switch vm.intervalsConnectionStatus {
            case .idle:
                Text(settings.isIntervalsConfigured ? "Key saved in Keychain" : "Not connected")
                    .font(.caption)
                    .foregroundColor(.secondary)
            case .testing:
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Testing connection...")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            case .connected(let name):
                Label("Connected as \(name)", systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.green)
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundColor(.red)
                    .lineLimit(2)
            }
            Spacer()
            Button("Test Connection") {
                Task { await vm.testIntervalsConnection() }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(!settings.isIntervalsConfigured || vm.intervalsConnectionStatus == .testing)
            .accessibilityIdentifier("settings_intervals_test_button")
        }
    }
    
    @ViewBuilder
    private func aiAssistantRows(vm: SettingsViewModel) -> some View {
        @Bindable var settings = vm.settings
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Gemini API Key")
                    .font(.subheadline.weight(.medium))
                Text("Required for AI Workout Coach")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            Spacer()
            SecureField("API Key", text: Binding(
                get: { settings.geminiApiKey ?? "" },
                set: { settings.setGeminiApiKey($0.isEmpty ? nil : $0) }
            ))
            .textFieldStyle(.roundedBorder)
            .frame(width: 200)
            .accessibilityIdentifier("settings_api_key_field")
        }
    }
    
    // MARK: - Components
    
    private func headerLabel(_ title: String, icon: String) -> some View {
        HStack {
            Image(systemName: icon)
            Text(title.uppercased())
        }
        .font(.system(size: 12, weight: .black))
        .foregroundColor(.secondary)
    }
    
    private func stepperInputRow(
        title: String,
        subtitle: String,
        value: Binding<Double>,
        unit: String,
        range: ClosedRange<Double>,
        step: Double
    ) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Text(subtitle)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            let clampedValue = Binding<Double>(
                get: { value.wrappedValue },
                set: { newValue in
                    guard newValue.isFinite else { return }
                    value.wrappedValue = min(range.upperBound, max(range.lowerBound, newValue))
                }
            )
            
            HStack(spacing: 12) {
                // Manual Entry / Display
                TextField("", value: clampedValue, format: .number.precision(.fractionLength(step < 1 ? 1 : 0)))
                    .focused($isNumericFieldFocused)
                    .accessibilityIdentifier("settings_field_\(title.lowercased().replacingOccurrences(of: " ", with: "_").replacingOccurrences(of: ".", with: ""))")
                    .multilineTextAlignment(.center)
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .frame(width: 60)
                    .padding(.vertical, 4)
                    .background(Color.secondary.opacity(0.1))
                    .cornerRadius(6)
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    #endif
                
                Text(unit)
                    .font(.caption2.bold())
                    .foregroundColor(.secondary)
                    .frame(width: 30, alignment: .leading)
                
                Stepper("", value: value, in: range, step: step)
                    .labelsHidden()
                    #if os(macOS)
                    .controlSize(.small)
                    #endif
            }
        }
    }
    
    @ViewBuilder
    private func zoneTable(title: String, ftp: Double?, lthr: Int?) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title)
                .font(.headline)
            
            VStack(spacing: 0) {
                zoneHeader()
                
                ForEach(WorkoutZone.allCases) { zone in
                    zoneRow(zone: zone, ftp: ftp, lthr: lthr)
                }
            }
            .padding(.vertical, 8)
            .background(Color.secondary.opacity(0.05))
            .cornerRadius(12)
        }
    }
    
    @ViewBuilder
    private func zoneHeader() -> some View {
        HStack {
            Text("Zone").frame(width: 80, alignment: .leading)
            Text("Name").frame(maxWidth: .infinity, alignment: .leading)
            Text("Range").frame(width: 100, alignment: .trailing)
        }
        .font(.caption.bold())
        .foregroundColor(.secondary)
        .padding(.bottom, 8)
        .padding(.horizontal, 12)
    }
    
    @ViewBuilder
    private func zoneRow(zone: WorkoutZone, ftp: Double?, lthr: Int?) -> some View {
        HStack {
            // Color Pill
            HStack {
                Circle()
                    .fill(zone.color)
                    .frame(width: 8, height: 8)
                Text("Z\(zone.rawValue)")
                    .font(.system(.caption, design: .monospaced, weight: .bold))
            }
            .frame(width: 80, alignment: .leading)
            
            Text(zone.name)
                .font(.caption)
                .frame(maxWidth: .infinity, alignment: .leading)
            
            if let f = ftp {
                let range = zone.powerRange(ftp: f)
                let rangeText = range.max.map { "\(range.min)–\($0) W" } ?? ">\(range.min) W"
                Text(rangeText)
                    .font(.system(.caption, design: .monospaced))
                    .frame(width: 100, alignment: .trailing)
            } else if let l = lthr {
                let range = zone.hrRange(lthr: l)
                let rangeText = range.max.map { "\(range.min)–\($0) bpm" } ?? ">\(range.min) bpm"
                Text(rangeText)
                    .font(.system(.caption, design: .monospaced))
                    .frame(width: 100, alignment: .trailing)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(zone.rawValue % 2 == 0 ? Color.clear : Color.secondary.opacity(0.03))
    }
    
    // MARK: - Helpers
    
    private func intBinding(_ binding: Binding<Int>) -> Binding<Double> {
        Binding(
            get: { Double(binding.wrappedValue) },
            set: { binding.wrappedValue = Int(round($0)) }
        )
    }
    
    private func altitudeBinding(_ binding: Binding<Double?>) -> Binding<Double> {
        Binding(
            get: { binding.wrappedValue ?? 0.0 },
            set: { binding.wrappedValue = $0 }
        )
    }
    
    private func weightLbsBinding(_ kgBinding: Binding<Double>) -> Binding<Double> {
        Binding(
            get: { kgBinding.wrappedValue * 2.20462262 },
            set: { kgBinding.wrappedValue = $0 / 2.20462262 }
        )
    }
    
    private func altitudeFeetBinding(_ metersBinding: Binding<Double>) -> Binding<Double> {
        Binding(
            get: { metersBinding.wrappedValue * 3.28084 },
            set: { metersBinding.wrappedValue = $0 / 3.28084 }
        )
    }
    
    private func optionalAltitudeFeetBinding(_ metersBinding: Binding<Double?>) -> Binding<Double> {
        Binding(
            get: { (metersBinding.wrappedValue ?? 0.0) * 3.28084 },
            set: { metersBinding.wrappedValue = $0 / 3.28084 }
        )
    }
}

#Preview {
    NavigationStack {
        SettingsView(settings: SettingsManager())
    }
}
