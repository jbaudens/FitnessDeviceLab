import Foundation
import CoreBluetooth
import Combine
import Observation

public enum DeviceCapability: String, CaseIterable, Identifiable {
    case heartRate = "Heart Rate"
    case cyclingPower = "Power Meter"
    case fitnessMachine = "Smart Trainer"
    case cadence = "Cadence Sensor"
    
    public var id: String { rawValue }
}

public struct TimeSeriesDataPoint: Identifiable, Equatable {
    public let id = UUID()
    public let timestamp = Date()
    public let value: Double
    
    public init(value: Double) {
        self.value = value
    }
}

@Observable @MainActor
public class DiscoveredPeripheral: NSObject, Identifiable, SensorPeripheral {
    public let id: UUID
    public let peripheral: CBPeripheral
    
    public var name: String
    public var rssi: NSNumber
    public var isConnected: Bool = false
    public var expectedDisconnect: Bool = false
    
    // Static Data
    public var manufacturerName: String?
    public var modelNumber: String?
    public var firmwareRevision: String?
    
    // Dynamic Data
    public var heartRate: Int?
    public var cyclingPower: Int?
    public var cadence: Int?
    public var batteryLevel: Int?
    
    public var powerBalance: Double? // 0.0 to 100.0% (Left)
    
    // Capabilities
    public var capabilities: Set<DeviceCapability> = []
    
    // Connectivity State
    public var lastSeen: Date = Date()
    
    // Debug Data
    public var rawDataHex: String?
    
    // Latest RR Intervals
    public var latestRRIntervals: [Double] = []
    
    // Handlers
    private let hrHandler = HeartRateHandler()
    private let powerHandler = PowerMeterHandler()
    private let ftmsHandler = FTMSHandler()
    
    // FTMS & Cycling Power Control Point characteristics
    public var controlPointCharacteristic: CBCharacteristic?
    public var powerControlPointCharacteristic: CBCharacteristic?
    public var calibrationState: CalibrationState = .idle
    private var pendingCalibrationWrite: Bool = false
    
    public var supportsCalibration: Bool {
        powerControlPointCharacteristic != nil
    }
    
    // FTMS Capabilities (from 0x2ACC) exposed via handler
    public var supportsResistanceControl: Bool { ftmsHandler.supportsResistanceControl }
    public var supportsPowerControl: Bool { ftmsHandler.supportsPowerControl }
    public var supportsSimulationControl: Bool { ftmsHandler.supportsSimulationControl }
    
    public init(peripheral: CBPeripheral, rssi: NSNumber) {
        self.id = peripheral.identifier
        self.peripheral = peripheral
        self.name = peripheral.name ?? "Unknown Device"
        self.rssi = rssi
        super.init()
        self.peripheral.delegate = self
    }
    
    /// Clears transient live telemetry and FTMS/power handler state after disconnection
    /// so stale readings are not displayed and reconnections cleanly re-acquire FTMS control.
    public func resetOnDisconnect() {
        heartRate = nil
        cyclingPower = nil
        cadence = nil
        powerBalance = nil
        latestRRIntervals.removeAll()
        controlPointCharacteristic = nil
        powerControlPointCharacteristic = nil
        calibrationState = .idle
        pendingCalibrationWrite = false
        ftmsHandler.resetControlState()
        powerHandler.reset()
    }
}

extension DiscoveredPeripheral: CBPeripheralDelegate {
    // Standard Service UUIDs
    private static let heartRateServiceUUID = CBUUID(string: "180D")
    private static let cyclingPowerServiceUUID = CBUUID(string: "1818")
    private static let fitnessMachineServiceUUID = CBUUID(string: "1826")
    private static let cscServiceUUID = CBUUID(string: "1816") // Cycling Speed and Cadence
    private static let deviceInfoServiceUUID = CBUUID(string: "180A")
    private static let batteryServiceUUID = CBUUID(string: "180F")
    
    // Standard Characteristic UUIDs
    private static let heartRateMeasurementUUID = CBUUID(string: "2A37")
    private static let cyclingPowerMeasurementUUID = CBUUID(string: "2A63")
    private static let cyclingPowerControlPointUUID = CBUUID(string: "2A66")
    private static let indoorBikeDataUUID = CBUUID(string: "2AD2")
    private static let cscMeasurementUUID = CBUUID(string: "2A5B")
    private static let fitnessMachineControlPointUUID = CBUUID(string: "2AD9")
    private static let fitnessMachineFeatureUUID = CBUUID(string: "2ACC")
    private static let fitnessMachineStatusUUID = CBUUID(string: "2ADA")
    private static let supportedResistanceLevelRangeUUID = CBUUID(string: "2AD6")
    
    private static let manufacturerNameUUID = CBUUID(string: "2A29")
    private static let modelNumberUUID = CBUUID(string: "2A24")
    private static let firmwareRevisionUUID = CBUUID(string: "2A26")
    private static let batteryLevelUUID = CBUUID(string: "2A19")
    
    public func discoverServices() {
        let requested = [
            Self.heartRateServiceUUID,
            Self.cyclingPowerServiceUUID,
            Self.fitnessMachineServiceUUID,
            Self.cscServiceUUID,
            Self.deviceInfoServiceUUID,
            Self.batteryServiceUUID
        ]
        BLEDiagnosticsLogger.shared.log(
            .discovery,
            device: name,
            deviceID: id,
            message: "discoverServices requested=[\(requested.map(\.uuidString).joined(separator: ","))]"
        )
        peripheral.discoverServices(requested)
    }
    
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error {
            BLEDiagnosticsLogger.shared.log(
                .error,
                device: name,
                deviceID: id,
                message: "didDiscoverServices error=\(BLEDiagnosticsLogger.describeError(error))"
            )
            return
        }
        guard let services = peripheral.services else {
            BLEDiagnosticsLogger.shared.log(
                .discovery,
                device: name,
                deviceID: id,
                message: "didDiscoverServices services=nil"
            )
            return
        }
        BLEDiagnosticsLogger.shared.log(
            .discovery,
            device: name,
            deviceID: id,
            message: "didDiscoverServices found=[\(services.map(\.uuid.uuidString).joined(separator: ","))]"
        )
        for service in services {
            if service.uuid == Self.heartRateServiceUUID { self.capabilities.insert(.heartRate) }
            if service.uuid == Self.cyclingPowerServiceUUID { self.capabilities.insert(.cyclingPower) }
            if service.uuid == Self.fitnessMachineServiceUUID { self.capabilities.insert(.fitnessMachine) }
            if service.uuid == Self.cscServiceUUID { self.capabilities.insert(.cadence) }
            
            switch service.uuid {
            case Self.heartRateServiceUUID:
                peripheral.discoverCharacteristics([Self.heartRateMeasurementUUID], for: service)
            case Self.cyclingPowerServiceUUID:
                peripheral.discoverCharacteristics([Self.cyclingPowerMeasurementUUID, Self.cyclingPowerControlPointUUID], for: service)
            case Self.fitnessMachineServiceUUID:
                peripheral.discoverCharacteristics([
                    Self.indoorBikeDataUUID,
                    Self.fitnessMachineControlPointUUID,
                    Self.fitnessMachineFeatureUUID,
                    Self.fitnessMachineStatusUUID,
                    Self.supportedResistanceLevelRangeUUID
                ], for: service)
            case Self.cscServiceUUID:
                peripheral.discoverCharacteristics([Self.cscMeasurementUUID], for: service)
            case Self.deviceInfoServiceUUID:
                peripheral.discoverCharacteristics([Self.manufacturerNameUUID, Self.modelNumberUUID, Self.firmwareRevisionUUID], for: service)
            case Self.batteryServiceUUID:
                peripheral.discoverCharacteristics([Self.batteryLevelUUID], for: service)
            default:
                break
            }
        }
    }
    
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        if let error {
            BLEDiagnosticsLogger.shared.log(
                .error,
                device: name,
                deviceID: id,
                message: "didDiscoverCharacteristics service=\(service.uuid.uuidString) error=\(BLEDiagnosticsLogger.describeError(error))"
            )
            return
        }
        guard let characteristics = service.characteristics else { return }
        let summary = characteristics.map { "\($0.uuid.uuidString)(\(BLEDiagnosticsLogger.describeProperties($0.properties)))" }.joined(separator: ", ")
        BLEDiagnosticsLogger.shared.log(
            .discovery,
            device: name,
            deviceID: id,
            message: "didDiscoverCharacteristics service=\(service.uuid.uuidString) chars=[\(summary)]"
        )
        for characteristic in characteristics {
            if characteristic.uuid == Self.fitnessMachineControlPointUUID {
                self.controlPointCharacteristic = characteristic
                if characteristic.properties.contains(.indicate) || characteristic.properties.contains(.notify) {
                    BLEDiagnosticsLogger.shared.log(
                        .discovery,
                        device: name,
                        deviceID: id,
                        message: "setNotifyValue(true) char=\(characteristic.uuid.uuidString)"
                    )
                    peripheral.setNotifyValue(true, for: characteristic)
                }
                continue
            }
            if characteristic.uuid == Self.cyclingPowerControlPointUUID {
                // Defer enabling indications on 0x2A66 until calibration is explicitly requested
                // so power meters like Garmin Vector 3 aren't destabilized during initial connection.
                self.powerControlPointCharacteristic = characteristic
                BLEDiagnosticsLogger.shared.log(
                    .discovery,
                    device: name,
                    deviceID: id,
                    message: "deferredNotify char=\(characteristic.uuid.uuidString) (on-demand calibration)"
                )
                continue
            }
            
            if characteristic.properties.contains(.read) {
                peripheral.readValue(for: characteristic)
            }
            if characteristic.properties.contains(.notify) {
                BLEDiagnosticsLogger.shared.log(
                    .discovery,
                    device: name,
                    deviceID: id,
                    message: "setNotifyValue(true) char=\(characteristic.uuid.uuidString)"
                )
                peripheral.setNotifyValue(true, for: characteristic)
            }
        }
    }
    
    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        if let error {
            BLEDiagnosticsLogger.shared.log(
                .error,
                device: name,
                deviceID: id,
                message: "didUpdateValue char=\(characteristic.uuid.uuidString) error=\(BLEDiagnosticsLogger.describeError(error))"
            )
            return
        }
        guard let data = characteristic.value else { return }
        
        self.rawDataHex = data.map { String(format: "%02hhx", $0) }.joined(separator: " ")
        
        var parsedSummary = ""
        switch characteristic.uuid {
        case Self.fitnessMachineFeatureUUID:
            ftmsHandler.parseFeatures(data: data, peripheral: self)
            parsedSummary = "ftmsFeatures res=\(supportsResistanceControl) pwr=\(supportsPowerControl) sim=\(supportsSimulationControl)"
        case Self.supportedResistanceLevelRangeUUID:
            ftmsHandler.parseResistanceRange(data: data)
            parsedSummary = "ftmsResistanceRange"
        case Self.heartRateMeasurementUUID:
            hrHandler.handleMeasurement(data: data, peripheral: self)
            parsedSummary = "hr=\(heartRate.map(String.init) ?? "nil") rrCount=\(latestRRIntervals.count)"
        case Self.cyclingPowerMeasurementUUID:
            powerHandler.handleCyclingPowerMeasurement(data: data, peripheral: self)
            let balStr = powerBalance.map { String(format: "%.1f%%L", $0) } ?? "nil"
            parsedSummary = "pwr=\(cyclingPower.map(String.init) ?? "nil")W bal=\(balStr) cad=\(cadence.map(String.init) ?? "nil")"
        case Self.cyclingPowerControlPointUUID:
            if let result = powerHandler.parseControlPointResponse(data) {
                self.calibrationState = result
                parsedSummary = "cpResp calState=\(result)"
            } else {
                parsedSummary = "cpResp unparsed"
            }
        case Self.cscMeasurementUUID:
            powerHandler.handleCSCMeasurement(data: data, peripheral: self)
            parsedSummary = "csc cad=\(cadence.map(String.init) ?? "nil")"
        case Self.indoorBikeDataUUID:
            ftmsHandler.handleIndoorBikeData(data: data, peripheral: self)
            parsedSummary = "ibd pwr=\(cyclingPower.map(String.init) ?? "nil")W cad=\(cadence.map(String.init) ?? "nil") hr=\(heartRate.map(String.init) ?? "nil")"
        case Self.fitnessMachineControlPointUUID:
            ftmsHandler.handleControlPointResponse(data: data, peripheral: self)
            parsedSummary = "ftmsCPResp"
        case Self.fitnessMachineStatusUUID:
            parsedSummary = "ftmsStatus"
        case Self.manufacturerNameUUID:
            self.manufacturerName = String(data: data, encoding: .utf8)
            parsedSummary = "mfr=\(manufacturerName ?? "nil")"
        case Self.modelNumberUUID:
            self.modelNumber = String(data: data, encoding: .utf8)
            parsedSummary = "model=\(modelNumber ?? "nil")"
        case Self.firmwareRevisionUUID:
            self.firmwareRevision = String(data: data, encoding: .utf8)
            parsedSummary = "fw=\(firmwareRevision ?? "nil")"
        case Self.batteryLevelUUID:
            if let level = data.first {
                self.batteryLevel = Int(level)
            }
            parsedSummary = "batt=\(batteryLevel.map(String.init) ?? "nil")%"
        default:
            parsedSummary = "unhandled"
        }
        
        BLEDiagnosticsLogger.shared.log(
            .rx,
            device: name,
            deviceID: id,
            message: "char=\(characteristic.uuid.uuidString) \(parsedSummary)",
            rawData: data
        )
    }
    
    public func setTargetPower(_ watts: Int) {
        ftmsHandler.setTargetPower(watts, peripheral: self)
    }
    
    public func setResistanceLevel(_ level: Double) {
        ftmsHandler.setResistanceLevel(level, peripheral: self)
    }
    
    public func requestZeroOffsetCalibration() {
        guard let cp = powerControlPointCharacteristic, isConnected else {
            BLEDiagnosticsLogger.shared.log(
                .error,
                device: name,
                deviceID: id,
                message: "requestZeroOffsetCalibration unavailable hasCP=\(powerControlPointCharacteristic != nil) isConnected=\(isConnected)"
            )
            calibrationState = .failed("Zero-offset calibration unavailable")
            return
        }
        calibrationState = .calibrating
        let cmd = PowerMeterHandler.startManualZeroOffsetCommand
        if cp.isNotifying {
            pendingCalibrationWrite = false
            BLEDiagnosticsLogger.shared.log(
                .tx,
                device: name,
                deviceID: id,
                message: "writeValue char=\(cp.uuid.uuidString) zeroOffset",
                rawData: cmd
            )
            peripheral.writeValue(cmd, for: cp, type: .withResponse)
        } else if cp.properties.contains(.indicate) || cp.properties.contains(.notify) {
            pendingCalibrationWrite = true
            BLEDiagnosticsLogger.shared.log(
                .tx,
                device: name,
                deviceID: id,
                message: "setNotifyValue(true) char=\(cp.uuid.uuidString) beforeZeroOffset"
            )
            peripheral.setNotifyValue(true, for: cp)
        } else {
            pendingCalibrationWrite = false
            BLEDiagnosticsLogger.shared.log(
                .tx,
                device: name,
                deviceID: id,
                message: "writeValue char=\(cp.uuid.uuidString) zeroOffset (noNotifyProp)",
                rawData: cmd
            )
            peripheral.writeValue(cmd, for: cp, type: .withResponse)
        }
    }
    
    public func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        if let error {
            BLEDiagnosticsLogger.shared.log(
                .error,
                device: name,
                deviceID: id,
                message: "didUpdateNotificationState char=\(characteristic.uuid.uuidString) isNotifying=\(characteristic.isNotifying) error=\(BLEDiagnosticsLogger.describeError(error))"
            )
        } else {
            BLEDiagnosticsLogger.shared.log(
                .discovery,
                device: name,
                deviceID: id,
                message: "didUpdateNotificationState char=\(characteristic.uuid.uuidString) isNotifying=\(characteristic.isNotifying)"
            )
        }
        
        guard characteristic.uuid == Self.cyclingPowerControlPointUUID, pendingCalibrationWrite else { return }
        pendingCalibrationWrite = false
        if let error {
            calibrationState = .failed("Calibration unavailable: \(error.localizedDescription)")
            return
        }
        guard isConnected else {
            calibrationState = .failed("Sensor disconnected")
            return
        }
        let cmd = PowerMeterHandler.startManualZeroOffsetCommand
        BLEDiagnosticsLogger.shared.log(
            .tx,
            device: name,
            deviceID: id,
            message: "writeValue char=\(characteristic.uuid.uuidString) zeroOffset (afterNotifyReady)",
            rawData: cmd
        )
        peripheral.writeValue(cmd, for: characteristic, type: .withResponse)
    }
    
    public func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        if let error {
            BLEDiagnosticsLogger.shared.log(
                .error,
                device: name,
                deviceID: id,
                message: "didWriteValue char=\(characteristic.uuid.uuidString) error=\(BLEDiagnosticsLogger.describeError(error))"
            )
        } else {
            BLEDiagnosticsLogger.shared.log(
                .tx,
                device: name,
                deviceID: id,
                message: "didWriteValue char=\(characteristic.uuid.uuidString) ok"
            )
        }
    }
}

extension DiscoveredPeripheral: FTMSControlPointTransport {
    public var hasControlPoint: Bool {
        controlPointCharacteristic != nil
    }
    
    public func writeControlPoint(_ data: Data) {
        guard let cp = controlPointCharacteristic else { return }
        BLEDiagnosticsLogger.shared.log(
            .tx,
            device: name,
            deviceID: id,
            message: "writeControlPoint char=\(cp.uuid.uuidString)",
            rawData: data
        )
        peripheral.writeValue(data, for: cp, type: .withResponse)
    }
}
