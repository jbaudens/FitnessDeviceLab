import Foundation
import CoreBluetooth
import Observation
import Testing
@testable import FitnessDeviceLab

// MARK: - Deterministic Clock & Isolated Storage Helpers

/// Controllable clock for deterministic unit tests (eliminates `Date()` drift and `Task.sleep`).
final class TestClock {
    var current: Date
    
    init(start: Date = Date(timeIntervalSince1970: 1_710_792_000)) {
        self.current = start
    }
    
    func now() -> Date {
        current
    }
    
    func advance(by seconds: TimeInterval) {
        current = current.addingTimeInterval(seconds)
    }
}

/// Creates a unique isolated `UserDefaults` suite safe for parallel test execution.
func makeIsolatedUserDefaults() -> (defaults: UserDefaults, suiteName: String) {
    let suiteName = "com.fitnessdevicelab.tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defaults.removePersistentDomain(forName: suiteName)
    return (defaults, suiteName)
}

/// Creates a unique temporary directory for file export tests.
func makeTempExportDirectory() throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("FitnessDeviceLabTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

// MARK: - Settings & Location Mocks

@Observable
class MockSettingsProvider: SettingsProvider {
    var userFTP: Double = 200.0
    var maxHR: Int = 190
    var userLTHR: Int = 170
    var altitudeOverride: Double? = nil
    var userWeight: Double = 75.0
    var ftpAltitude: Double = 0.0
    var geminiApiKey: String? = nil
    var intervalsApiKey: String? = nil
    var intervalsAthleteID: String = "0"
    var unitSystem: UnitSystem = .metric
    var audioCuesEnabled: Bool = false
    var autoStartOnPedaling: Bool = false
    var scaleErgToAltitude: Bool = false
    var powerMatchEnabled: Bool = false
    var metricsSettings: MetricsSettings {
        MetricsSettings(userFTP: userFTP, userWeight: userWeight, ftpAltitude: ftpAltitude)
    }
    
    func setUserFTP(_ value: Double) { userFTP = value }
    func setMaxHR(_ value: Int) { maxHR = value }
    func setUserLTHR(_ value: Int) { userLTHR = value }
    func setAltitudeOverride(_ value: Double?) { altitudeOverride = value }
    func setUserWeight(_ value: Double) { userWeight = value }
    func setFTPAltitude(_ value: Double) { ftpAltitude = value }
    func setGeminiApiKey(_ value: String?) { geminiApiKey = value }
}

class MockLocationProvider: LocationProvider {
    var currentAltitude: Double? = 100.0
}

// MARK: - Bluetooth & FTMS Mocks

@Observable
class MockTrainer: NSObject, SensorPeripheral, ResistanceControllable {
    let id: UUID
    let name: String
    var isConnected = true
    var expectedDisconnect = false
    var manufacturerName: String? = "Mock"
    var modelNumber: String? = "Mock-1"
    var capabilities: Set<DeviceCapability> = [.cyclingPower, .fitnessMachine]
    
    var supportsPowerControl: Bool = true
    var supportsResistanceControl: Bool = true
    
    var heartRate: Int? = nil
    var cyclingPower: Int? = 0
    var cadence: Int? = 0
    var powerBalance: Double? = 50.0
    var latestRRIntervals: [Double] = []
    
    var lastSetTargetPower: Int?
    var lastSetResistanceLevel: Double?
    private(set) var receivedTargetPowers: [Int] = []
    private(set) var receivedResistanceLevels: [Double] = []
    
    init(id: UUID = UUID(), name: String = "Mock Trainer") {
        self.id = id
        self.name = name
        super.init()
    }

    func setTargetPower(_ watts: Int) {
        lastSetTargetPower = watts
        receivedTargetPowers.append(watts)
    }
    
    func setResistanceLevel(_ level: Double) {
        lastSetResistanceLevel = level
        receivedResistanceLevels.append(level)
    }
}

/// Hardware-free `BluetoothDriver` spy for testing `BluetoothManager` and ViewModels without `CBCentralManager`.
final class MockBluetoothDriver: BluetoothDriver {
    var state: CBManagerState
    var isScanning: Bool = false
    var peripherals: [any SensorPeripheral] = []
    var pendingConnectionIDs: Set<UUID> = []
    var onUpdate: (() -> Void)?
    var onError: ((AppError.BluetoothError) -> Void)?
    
    private(set) var startScanningCallCount = 0
    private(set) var stopScanningCallCount = 0
    private(set) var connectedPeripheralIDs: [UUID] = []
    private(set) var disconnectedPeripheralIDs: [UUID] = []
    
    init(state: CBManagerState = .poweredOn) {
        self.state = state
    }
    
    func startScanning() {
        startScanningCallCount += 1
        isScanning = true
        onUpdate?()
    }
    
    func stopScanning() {
        stopScanningCallCount += 1
        isScanning = false
        onUpdate?()
    }
    
    func connect(peripheral: any SensorPeripheral) {
        connectedPeripheralIDs.append(peripheral.id)
        pendingConnectionIDs.insert(peripheral.id)
        onUpdate?()
    }
    
    func disconnect(peripheral: any SensorPeripheral) {
        disconnectedPeripheralIDs.append(peripheral.id)
        pendingConnectionIDs.remove(peripheral.id)
        onUpdate?()
    }
    
    func simulateStateChange(_ newState: CBManagerState) {
        state = newState
        onUpdate?()
    }
    
    func simulateError(_ error: AppError.BluetoothError) {
        onError?(error)
    }
}

/// Spy transport for testing `FTMSHandler` control-point state machine without CoreBluetooth objects.
@MainActor
final class MockFTMSControlPointTransport: FTMSControlPointTransport {
    var isConnected: Bool = true
    var hasControlPoint: Bool = true
    private(set) var writtenPayloads: [Data] = []
    
    func writeControlPoint(_ data: Data) {
        writtenPayloads.append(data)
    }
    
    func clearWrites() {
        writtenPayloads.removeAll()
    }
}
