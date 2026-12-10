import Foundation
import SwiftUI
import Observation
import CoreBluetooth

// MARK: - Core Capability Protocols

public protocol HeartRateProviding: AnyObject, Observation.Observable {
    var id: UUID { get }
    var name: String { get }
    var isConnected: Bool { get }
    var heartRate: Int? { get }
    var latestRRIntervals: [Double] { get set }
}

public protocol PowerProviding: AnyObject, Observation.Observable {
    var id: UUID { get }
    var name: String { get }
    var isConnected: Bool { get }
    var cyclingPower: Int? { get }
    var powerBalance: Double? { get }
}

public protocol CadenceProviding: AnyObject, Observation.Observable {
    var id: UUID { get }
    var name: String { get }
    var isConnected: Bool { get }
    var cadence: Int? { get }
}

public protocol ResistanceControllable: AnyObject, Observation.Observable {
    var id: UUID { get }
    var name: String { get }
    var isConnected: Bool { get }
    
    var supportsPowerControl: Bool { get }
    var supportsResistanceControl: Bool { get }
    
    func setTargetPower(_ watts: Int)
    func setResistanceLevel(_ level: Double)
}

/// Lifecycle state of a BLE power meter zero-offset calibration request.
nonisolated public enum CalibrationState: Equatable, Sendable {
    case idle
    case calibrating
    case succeeded(offset: Int?)
    case failed(String)
}

// MARK: - Base Peripheral Protocol

public protocol SensorPeripheral: AnyObject, Observation.Observable {
    var id: UUID { get }
    var name: String { get }
    var isConnected: Bool { get }
    var expectedDisconnect: Bool { get set }
    
    var manufacturerName: String? { get }
    var modelNumber: String? { get }
    
    var capabilities: Set<DeviceCapability> { get }
    
    var heartRate: Int? { get }
    var cyclingPower: Int? { get }
    var cadence: Int? { get }
    var powerBalance: Double? { get }
    var latestRRIntervals: [Double] { get set }
    
    var supportsPowerControl: Bool { get }
    var supportsResistanceControl: Bool { get }
    
    var supportsCalibration: Bool { get }
    var calibrationState: CalibrationState { get }
    
    func setTargetPower(_ watts: Int)
    func setResistanceLevel(_ level: Double)
    func requestZeroOffsetCalibration()
}

public extension SensorPeripheral {
    var supportsCalibration: Bool { false }
    var calibrationState: CalibrationState { .idle }
    func requestZeroOffsetCalibration() {}
}

// MARK: - Internal Bluetooth Driver Protocol

public protocol BluetoothDriver: AnyObject {
    var state: CBManagerState { get }
    var isScanning: Bool { get }
    var peripherals: [any SensorPeripheral] { get }
    var pendingConnectionIDs: Set<UUID> { get }
    
    func startScanning()
    func stopScanning()
    func connect(peripheral: any SensorPeripheral)
    func disconnect(peripheral: any SensorPeripheral)
    
    var onUpdate: (() -> Void)? { get set }
    var onError: ((AppError.BluetoothError) -> Void)? { get set }
}

public extension BluetoothDriver {
    var pendingConnectionIDs: Set<UUID> { [] }
}

/// Abstracts the FTMS Control Point write channel so FTMS handshake logic can be tested without CoreBluetooth hardware.
@MainActor
public protocol FTMSControlPointTransport: AnyObject {
    var isConnected: Bool { get }
    var hasControlPoint: Bool { get }
    func writeControlPoint(_ data: Data)
}

/// Abstracts secure credential persistence (Keychain in production, in-memory in tests).
public protocol SecretStoring: Sendable {
    func saveString(_ value: String, service: String, account: String)
    func readString(service: String, account: String) -> String?
    func delete(service: String, account: String)
}

// MARK: - Location Protocol

public protocol LocationProvider: AnyObject {
    var currentAltitude: Double? { get }
}
