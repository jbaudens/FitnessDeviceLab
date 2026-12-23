import Foundation
import Observation
import CoreBluetooth
import AudioToolbox

@Observable
public class BluetoothManager: NSObject {
    
    // MARK: - Observable State for UI
    public var state: CBManagerState = .unknown
    public var isScanning = false
    
    // Changed to a stored property so @Observable can track changes effectively
    public var peripherals: [any SensorPeripheral] = []
    public var connectingPeripheralIDs: Set<UUID> = []
    
    public func isConnecting(_ peripheral: any SensorPeripheral) -> Bool {
        connectingPeripheralIDs.contains(peripheral.id)
    }
    
    // MARK: - Internal State
    private let driver: any BluetoothDriver
    private let settings: SettingsProvider
    private let errorManager: ErrorManager
    private var simulatedPeripherals: [SimulatedPeripheral] = []
    
    /// When `true`, newly created simulated peripherals produce deterministic jitter-free telemetry (useful for UI tests).
    public var deterministicSimulation: Bool = false
    
    public init(settings: SettingsProvider, errorManager: ErrorManager, driver: (any BluetoothDriver)? = nil) {
        let resolvedDriver = driver ?? RealBluetoothDriver()
        self.driver = resolvedDriver
        self.settings = settings
        self.errorManager = errorManager
        super.init()
        
        // Link the driver's state to our orchestrator
        self.driver.onUpdate = { [weak self] in
            guard let self = self else { return }
            let oldState = self.state
            self.state = self.driver.state
            self.isScanning = self.driver.isScanning
            self.connectingPeripheralIDs = self.driver.pendingConnectionIDs
            self.refreshCombinedPeripherals()
            
            // Report errors if state changed to a failure state
            if oldState != self.state {
                switch self.state {
                case .poweredOff:
                    self.errorManager.report(.bluetooth(.poweredOff))
                case .unauthorized:
                    self.errorManager.report(.bluetooth(.unauthorized))
                default:
                    break
                }
            }
        }
        
        self.driver.onError = { [weak self] bleError in
            self?.errorManager.report(.bluetooth(bleError))
        }
        
        // Initial sync
        self.state = self.driver.state
        self.isScanning = self.driver.isScanning
        self.connectingPeripheralIDs = self.driver.pendingConnectionIDs
        self.refreshCombinedPeripherals()
    }
    
    // MARK: - Internal Helpers
    
    private func refreshCombinedPeripherals() {
        // We update the stored property explicitly to trigger UI refresh
        self.peripherals = driver.peripherals + simulatedPeripherals
    }
    
    // MARK: - Simulation Controls
    
    public func addSimulatedDevice(name: String) {
        let sim = SimulatedPeripheral(name: name, settings: settings, deterministic: deterministicSimulation)
        simulatedPeripherals.append(sim)
        refreshCombinedPeripherals()
    }
    
    public func removeSimulatedDevice(id: UUID) {
        for sim in simulatedPeripherals where sim.id == id {
            sim.isConnected = false
            sim.stopSimulation()
        }
        simulatedPeripherals.removeAll { $0.id == id }
        refreshCombinedPeripherals()
    }
    
    // MARK: - Standard Actions
    
    public func startScanning() {
        driver.startScanning()
    }
    
    public func stopScanning() {
        driver.stopScanning()
    }
    
    public func connect(peripheral: any SensorPeripheral) {
        if let sim = peripheral as? SimulatedPeripheral {
            sim.isConnected = true
            refreshCombinedPeripherals()
        } else {
            driver.connect(peripheral: peripheral)
        }
    }
    
    public func disconnect(peripheral: any SensorPeripheral) {
        if let sim = peripheral as? SimulatedPeripheral {
            sim.isConnected = false
            refreshCombinedPeripherals()
        } else {
            driver.disconnect(peripheral: peripheral)
        }
    }
}

// MARK: - Real Bluetooth Driver Implementation

internal class RealBluetoothDriver: NSObject, BluetoothDriver, CBCentralManagerDelegate {
    var state: CBManagerState = .unknown
    var isScanning = false
    var peripherals: [any SensorPeripheral] = []
    var onUpdate: (() -> Void)?
    var onError: ((AppError.BluetoothError) -> Void)?
    
    private var centralManager: CBCentralManager?
    private var pendingScan = false
    internal var pendingConnectionIDs: Set<UUID> = []
    internal let connectionTimeout: Duration
    private var connectionTimeoutTasks: [UUID: Task<Void, Never>] = [:]
    
    private let serviceUUIDs = [
        CBUUID(string: "180D"), CBUUID(string: "1818"), 
        CBUUID(string: "1826"), CBUUID(string: "1816")
    ]
    
    init(connectionTimeout: Duration = .seconds(15)) {
        self.connectionTimeout = connectionTimeout
        super.init()
        let manager = CBCentralManager(delegate: self, queue: .main)
        self.centralManager = manager
        self.state = manager.state
    }
    
    /// Removes peripherals that are neither connected nor awaiting an in-flight/auto-reconnect connection.
    internal func pruneUnconnectedPeripherals() {
        peripherals.removeAll { !$0.isConnected && !pendingConnectionIDs.contains($0.id) }
    }
    
    /// Surfaces peripherals already connected at the OS level (e.g., held by another app or cached by iOS/macOS)
    /// so they appear in the device list even if they are not currently broadcasting advertisements.
    private func recoverSystemConnectedPeripherals(from central: CBCentralManager) {
        let systemConnected = central.retrieveConnectedPeripherals(withServices: serviceUUIDs)
        for peripheral in systemConnected {
            if let existing = peripherals.first(where: { $0.id == peripheral.identifier }) as? DiscoveredPeripheral {
                existing.peripheral.delegate = existing
                existing.lastSeen = Date()
                if let name = peripheral.name, !name.isEmpty, existing.name == "Unknown Device" {
                    existing.name = name
                }
            } else {
                let discovered = DiscoveredPeripheral(peripheral: peripheral, rssi: NSNumber(value: -50))
                discovered.lastSeen = Date()
                peripherals.append(discovered)
            }
        }
    }
    
    /// Schedules a bounded timeout for a user-initiated BLE connection so a missed handshake never leaves
    /// the sensor stuck in a permanent "Connecting" state (CoreBluetooth `connect(_:options:)` never times out).
    @discardableResult
    internal func scheduleConnectionTimeout(for id: UUID, name: String) -> Task<Void, Never> {
        connectionTimeoutTasks[id]?.cancel()
        let timeout = connectionTimeout
        let task = Task { [weak self] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled, let self, self.pendingConnectionIDs.contains(id) else { return }
            self.connectionTimeoutTasks.removeValue(forKey: id)
            self.pendingConnectionIDs.remove(id)
            if let disc = self.peripherals.first(where: { $0.id == id }) as? DiscoveredPeripheral {
                disc.expectedDisconnect = true
                self.centralManager?.cancelPeripheralConnection(disc.peripheral)
            }
            self.onError?(.connectionFailed(name))
            self.onUpdate?()
        }
        connectionTimeoutTasks[id] = task
        return task
    }
    
    private func cancelConnectionTimeout(for id: UUID) {
        connectionTimeoutTasks.removeValue(forKey: id)?.cancel()
    }
    
    private func cancelAllConnectionTimeouts() {
        for task in connectionTimeoutTasks.values {
            task.cancel()
        }
        connectionTimeoutTasks.removeAll()
    }
    
    func startScanning() {
        guard let centralManager else { return }
        if centralManager.state == .poweredOn {
            pruneUnconnectedPeripherals()
            recoverSystemConnectedPeripherals(from: centralManager)
            isScanning = true
            centralManager.scanForPeripherals(withServices: serviceUUIDs, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
            onUpdate?()
        } else {
            pendingScan = true
        }
    }
    
    func stopScanning() {
        centralManager?.stopScan()
        isScanning = false
        pendingScan = false
        onUpdate?()
    }
    
    func connect(peripheral: any SensorPeripheral) {
        guard let disc = peripheral as? DiscoveredPeripheral else { return }
        guard let centralManager, centralManager.state == .poweredOn else {
            onError?(.poweredOff)
            onUpdate?()
            return
        }
        
        disc.peripheral.delegate = disc
        
        if disc.peripheral.state == .connected {
            cancelConnectionTimeout(for: disc.id)
            pendingConnectionIDs.remove(disc.id)
            disc.isConnected = true
            disc.expectedDisconnect = false
            disc.discoverServices()
            onUpdate?()
            return
        }
        
        disc.expectedDisconnect = false
        pendingConnectionIDs.insert(disc.id)
        centralManager.connect(disc.peripheral, options: nil)
        scheduleConnectionTimeout(for: disc.id, name: disc.name)
        onUpdate?()
    }
    
    func disconnect(peripheral: any SensorPeripheral) {
        if let disc = peripheral as? DiscoveredPeripheral {
            disc.expectedDisconnect = true
            cancelConnectionTimeout(for: disc.id)
            pendingConnectionIDs.remove(disc.id)
            centralManager?.cancelPeripheralConnection(disc.peripheral)
            onUpdate?()
        }
    }
    
    // MARK: - CBCentralManagerDelegate
    
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        self.state = central.state
        if state == .poweredOn && pendingScan {
            startScanning()
            pendingScan = false
        } else if state != .poweredOn {
            isScanning = false
            if state == .poweredOff || state == .resetting {
                cancelAllConnectionTimeouts()
                pendingConnectionIDs.removeAll()
            }
        }
        onUpdate?()
    }
    
    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String : Any], rssi RSSI: NSNumber) {
        var discoveredCapabilities: Set<DeviceCapability> = []
        if let serviceUUIDs = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] {
            for uuid in serviceUUIDs {
                if uuid == CBUUID(string: "180D") { discoveredCapabilities.insert(.heartRate) }
                if uuid == CBUUID(string: "1818") { discoveredCapabilities.insert(.cyclingPower) }
                if uuid == CBUUID(string: "1826") { discoveredCapabilities.insert(.fitnessMachine) }
                if uuid == CBUUID(string: "1816") { discoveredCapabilities.insert(.cadence) }
            }
        }
        
        if let existing = self.peripherals.first(where: { $0.id == peripheral.identifier }) as? DiscoveredPeripheral {
            existing.peripheral.delegate = existing
            existing.rssi = RSSI
            existing.lastSeen = Date()
            if let name = peripheral.name, !name.isEmpty, existing.name == "Unknown Device" {
                existing.name = name
            }
            existing.capabilities.formUnion(discoveredCapabilities)
        } else {
            let discovered = DiscoveredPeripheral(peripheral: peripheral, rssi: RSSI)
            discovered.capabilities = discoveredCapabilities
            discovered.lastSeen = Date()
            self.peripherals.append(discovered)
        }
        onUpdate?()
    }
    
    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        cancelConnectionTimeout(for: peripheral.identifier)
        pendingConnectionIDs.remove(peripheral.identifier)
        if let discovered = self.peripherals.first(where: { $0.id == peripheral.identifier }) as? DiscoveredPeripheral {
            discovered.isConnected = true
            discovered.expectedDisconnect = false
            discovered.discoverServices()
        }
        onUpdate?()
    }
    
    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        cancelConnectionTimeout(for: peripheral.identifier)
        pendingConnectionIDs.remove(peripheral.identifier)
        let name = peripheral.name ?? "Unknown Device"
        onError?(.connectionFailed(name))
        onUpdate?()
    }
    
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        cancelConnectionTimeout(for: peripheral.identifier)
        pendingConnectionIDs.remove(peripheral.identifier)
        if let discovered = self.peripherals.first(where: { $0.id == peripheral.identifier }) as? DiscoveredPeripheral {
            let wasConnected = discovered.isConnected
            let wasExpected = discovered.expectedDisconnect
            
            discovered.isConnected = false
            discovered.expectedDisconnect = false // Reset for future connections
            discovered.resetOnDisconnect()
            
            if wasConnected && !wasExpected {
                let name = peripheral.name ?? "Unknown Device"
                onError?(.unexpectedDisconnect(name))
                AudioServicesPlaySystemSound(1006)
                // Attempt auto-reconnect only if it was unexpected
                pendingConnectionIDs.insert(peripheral.identifier)
                central.connect(peripheral, options: nil)
            }
        }
        onUpdate?()
    }
}
