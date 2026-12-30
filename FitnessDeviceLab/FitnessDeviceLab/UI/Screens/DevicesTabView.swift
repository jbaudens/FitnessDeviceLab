import SwiftUI
import CoreBluetooth

struct DevicesTabView: View {
    @Bindable var viewModel: DevicesViewModel
    
    var body: some View {
        DevicesListContent(viewModel: viewModel)
    }
}

struct DevicesListContent: View {
    @Bindable var viewModel: DevicesViewModel
    @State private var showingDiagnostics = false
    
    var body: some View {
        List {
            Section {
                headerSection
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            
            if viewModel.peripherals.isEmpty {
                Section {
                    emptyStateView
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .frame(maxWidth: .infinity, minHeight: 400)
                }
            } else {
                Section {
                    ForEach(viewModel.peripherals, id: \.id) { peripheral in
                        PeripheralCardView(peripheral: peripheral, viewModel: viewModel)
                            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                }
            }
        }
        .adaptiveListStyle()
        .navigationTitle("Devices")
        .background(Color.systemGroupedBackground)
        .toolbar {
            ToolbarItem(placement: .adaptiveTrailing) {
                Button {
                    showingDiagnostics = true
                } label: {
                    Label("BLE Logs", systemImage: "doc.text.magnifyingglass")
                }
                .accessibilityIdentifier("devices_ble_logs_button")
            }
        }
        .sheet(isPresented: $showingDiagnostics) {
            BLEDiagnosticsView()
        }
    }
    
    private var headerSection: some View {
        VStack(spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("BLUETOOTH STATUS")
                        .font(.system(size: 10, weight: .black))
                        .foregroundColor(.secondary)
                    
                    HStack(spacing: 6) {
                        Circle()
                            .fill(viewModel.bluetoothManager.state == .poweredOn ? Color.green : Color.red)
                            .frame(width: 8, height: 8)
                        Text(stateDescription.uppercased())
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                    }
                }
                
                Spacer()
                
                #if DEBUG
                // Dev-only Add Fake Device Button
                Button(action: { viewModel.addSimulatedDevice(name: "Virtual Trainer \(viewModel.peripherals.count + 1)") }) {
                    Label("Add Virtual", systemImage: "plus.circle")
                        .font(.caption)
                        .fontWeight(.bold)
                }
                .buttonStyle(.bordered)
                .tint(.orange)
                .controlSize(.small)
                .accessibilityIdentifier("add_virtual_device")
                #endif
            }
            
            HStack {
                if viewModel.isScanning {
                    Button(role: .destructive, action: { viewModel.stopScanning() }) {
                        Label("Stop Scanning", systemImage: "stop.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("stop_scanning")
                } else {
                    Button(action: { viewModel.startScanning() }) {
                        Label("Search for Devices", systemImage: "magnifyingglass")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.bluetoothManager.state != .poweredOn)
                    .accessibilityIdentifier("start_scanning")
                }
            }
        }
        .padding()
        .background(Color.systemBackground)
        .cornerRadius(12)
        .padding(.horizontal)
        .padding(.top, 8)
    }
    
    private var emptyStateView: some View {
        VStack(spacing: 20) {
            Image(systemName: "antenna.radiowaves.left.and.right")
                .font(.system(size: 50))
                .foregroundColor(.secondary.opacity(0.5))
            Text("No Devices Discovered")
                .font(.headline)
                .foregroundColor(.secondary)
            Text("Ensure your sensors are awake and nearby, then tap Search.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
    }
    
    private var stateDescription: String {
        switch viewModel.bluetoothManager.state {
        case .poweredOn: return "Ready"
        case .poweredOff: return "Powered Off"
        case .unauthorized: return "Unauthorized"
        case .unsupported: return "Unsupported"
        case .resetting: return "Resetting..."
        default: return "Initializing..."
        }
    }
}

struct PeripheralCardView: View {
    let peripheral: any SensorPeripheral
    let viewModel: DevicesViewModel
    
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(peripheral.name)
                            .font(.headline)
                        
                        if peripheral is SimulatedPeripheral {
                            Text("VIRTUAL")
                                .font(.system(size: 8, weight: .black))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 2)
                                .background(Color.orange.opacity(0.2))
                                .foregroundColor(.orange)
                                .cornerRadius(4)
                        }
                    }
                    
                    HStack(spacing: 8) {
                        if peripheral.capabilities.contains(.heartRate) { capabilityBadge(icon: "heart.fill", label: "Heart Rate", color: .red) }
                        if peripheral.capabilities.contains(.cyclingPower) { capabilityBadge(icon: "bolt.fill", label: "Power Meter", color: .powerAccent) }
                        if peripheral.capabilities.contains(.cadence) { capabilityBadge(icon: "bicycle", label: "Cadence", color: .blue) }
                        if peripheral.capabilities.contains(.fitnessMachine) { capabilityBadge(icon: "cpu", label: "Smart Trainer", color: .green) }
                    }
                }
                
                Spacer()
                
                HStack(spacing: 8) {
                    if peripheral is SimulatedPeripheral {
                        Button(role: .destructive, action: { viewModel.removeSimulatedDevice(id: peripheral.id) }) {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityLabel("Remove \(peripheral.name)")
                    }
                    
                    let connecting = viewModel.isConnecting(peripheral)
                    Button(action: { viewModel.toggleConnection(for: peripheral) }) {
                        if connecting {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Cancel")
                                    .fontWeight(.bold)
                            }
                        } else {
                            Text(peripheral.isConnected ? "Disconnect" : "Connect")
                                .fontWeight(.bold)
                        }
                    }
                    .buttonStyle(.bordered)
                    .tint(peripheral.isConnected ? .red : (connecting ? .orange : .blue))
                    .controlSize(.small)
                    .accessibilityLabel(connecting ? "Cancel connecting to \(peripheral.name)" : (peripheral.isConnected ? "Disconnect \(peripheral.name)" : "Connect \(peripheral.name)"))
                    .accessibilityIdentifier("connect_button_\(peripheral.name.replacingOccurrences(of: " ", with: "_").lowercased())")
                }
            }
            .padding()
            
            if peripheral.isConnected {
                Divider().padding(.horizontal)
                
                HStack(spacing: 20) {
                    if let hr = viewModel.hrSensor(for: peripheral) {
                        inlineMetric(value: hr.heartRate.map(String.init) ?? "--", unit: "bpm", label: "Heart Rate", icon: "heart.fill", color: .red)
                    }
                    if let pwr = viewModel.powerSensor(for: peripheral) {
                        inlineMetric(value: pwr.cyclingPower.map(String.init) ?? "--", unit: "W", label: "Power", icon: "bolt.fill", color: .powerAccent)
                    }
                    if let cad = viewModel.cadenceSensor(for: peripheral) {
                        inlineMetric(value: cad.cadence.map(String.init) ?? "--", unit: "rpm", label: "Cadence", icon: "bicycle", color: .blue)
                    }
                    
                    Spacer()
                    
                    if peripheral.supportsCalibration {
                        calibrationControl(for: peripheral)
                    }
                    
                    if let disc = peripheral as? DiscoveredPeripheral, let battery = disc.batteryLevel {
                        VStack(spacing: 2) {
                            Image(systemName: batteryIconName(for: battery))
                                .foregroundColor(battery > 20 ? .green : .red)
                            Text("\(battery)%").font(.caption2.weight(.bold))
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("Battery \(battery) percent")
                    }
                }
                .padding()
                .background(Color.secondary.opacity(0.03))
            }
        }
        .background(Color.secondarySystemGroupedBackground)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(peripheral.isConnected ? Color.blue.opacity(0.3) : Color.clear, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.03), radius: 2, x: 0, y: 2)
    }

    @ViewBuilder
    private func calibrationControl(for peripheral: any SensorPeripheral) -> some View {
        VStack(alignment: .trailing, spacing: 3) {
            Button {
                peripheral.requestZeroOffsetCalibration()
            } label: {
                if case .calibrating = peripheral.calibrationState {
                    HStack(spacing: 4) {
                        ProgressView().controlSize(.mini)
                        Text("Zeroing...")
                    }
                    .font(.caption2.weight(.bold))
                } else {
                    Label("Calibrate", systemImage: "scope")
                        .font(.caption2.weight(.bold))
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .disabled(peripheral.calibrationState == .calibrating)
            .accessibilityIdentifier("calibrate_button_\(peripheral.name.replacingOccurrences(of: " ", with: "_").lowercased())")
            
            switch peripheral.calibrationState {
            case .succeeded(let offset):
                Text(offset.map { "Zero: \($0)" } ?? "Calibrated")
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(.green)
            case .failed(let message):
                Text(message)
                    .font(.caption2)
                    .foregroundColor(.red)
                    .lineLimit(1)
            case .idle, .calibrating:
                EmptyView()
            }
        }
    }
    
    private func batteryIconName(for level: Int) -> String {
        switch level {
        case 88...100: return "battery.100"
        case 63..<88: return "battery.75"
        case 38..<63: return "battery.50"
        case 13..<38: return "battery.25"
        default: return "battery.0"
        }
    }
    
    private func capabilityBadge(icon: String, label: String, color: Color) -> some View {
        Image(systemName: icon)
            .font(.caption2)
            .padding(5)
            .background(color.opacity(0.12))
            .foregroundColor(color)
            .clipShape(Circle())
            .accessibilityLabel(label)
    }
    
    private func inlineMetric(value: String, unit: String, label: String, icon: String, color: Color) -> some View {
        HStack(alignment: .lastTextBaseline, spacing: 3) {
            Image(systemName: icon).font(.caption2).foregroundColor(color)
            Text(value).font(.system(.headline, design: .rounded).weight(.bold)).monospacedDigit()
            Text(unit).font(.caption2.weight(.bold)).foregroundColor(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
        .accessibilityValue("\(value) \(unit)")
    }
}

#Preview("Devices Tab") {
    let settings = SettingsManager()
    let errorManager = ErrorManager()
    let bluetooth = BluetoothManager(settings: settings, errorManager: errorManager)
    let viewModel = DevicesViewModel(bluetoothManager: bluetooth)
    
    NavigationStack {
        DevicesTabView(viewModel: viewModel)
    }
}

#Preview("Peripheral Card") {
    let settings = SettingsManager()
    let errorManager = ErrorManager()
    let bluetooth = BluetoothManager(settings: settings, errorManager: errorManager)
    let viewModel = DevicesViewModel(bluetoothManager: bluetooth)
    let peripheral = SimulatedPeripheral(name: "Wahoo KICKR", settings: settings)
    
    VStack {
        PeripheralCardView(peripheral: peripheral, viewModel: viewModel)
            .padding()
        
        let connectedPeripheral = SimulatedPeripheral(name: "Garmin HRM", settings: settings)
        let _ = {
            connectedPeripheral.isConnected = true
            connectedPeripheral.heartRate = 145
            return true
        }()
        
        PeripheralCardView(peripheral: connectedPeripheral, viewModel: viewModel)
            .padding()
    }
    .background(Color.systemGroupedBackground)
}
