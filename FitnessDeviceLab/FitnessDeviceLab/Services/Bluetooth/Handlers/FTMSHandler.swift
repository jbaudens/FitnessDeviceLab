import Foundation
import CoreBluetooth
import Observation

@Observable @MainActor
class FTMSHandler {
    // FTMS Range Data
    var minResistance: Double = 0
    var maxResistance: Double = 100
    var resistanceIncrement: Double = 1.0
    
    // FTMS Capabilities
    var supportsResistanceControl = false
    var supportsPowerControl = false
    var supportsSimulationControl = false
    
    // State
    var isControlRequested = false
    var isMachineStarted = false
    var pendingPower: Int?
    var pendingResistance: Double?
    
    @ObservationIgnored
    internal var controlRetryCount = 0
    @ObservationIgnored
    internal let maxControlRetries = 3
    @ObservationIgnored
    private var retryTask: Task<Void, Never>?
    @ObservationIgnored
    private let retryDelay: Duration
    
    init(retryDelay: Duration = .seconds(1.0)) {
        self.retryDelay = retryDelay
    }
    
    /// Awaits any scheduled control-retry task (primarily for deterministic testing).
    internal func waitForRetry() async {
        await retryTask?.value
    }
    
    func parseFeatures(data: Data, peripheral: DiscoveredPeripheral) {
        parseFeatures(data: data)
    }
    
    func parseFeatures(data: Data) {
        guard data.count >= 8 else { return }
        let targetFeatures = UInt32(data[4]) | (UInt32(data[5]) << 8) | (UInt32(data[6]) << 16) | (UInt32(data[7]) << 24)
        
        // FTMS v1.0 Table 4.4 — Target Setting Features bitmask:
        // Bit 2 (0x0004): Resistance Target Setting Supported
        // Bit 3 (0x0008): Power Target Setting Supported
        // Bit 13 (0x2000): Indoor Bike Simulation Parameters Supported
        self.supportsResistanceControl = (targetFeatures & 0x0004) != 0
        self.supportsPowerControl = (targetFeatures & 0x0008) != 0
        self.supportsSimulationControl = (targetFeatures & 0x2000) != 0
    }
    
    func parseResistanceRange(data: Data) {
        guard data.count >= 6 else { return }
        
        let minRaw = Int16(bitPattern: UInt16(data[0]) | (UInt16(data[1]) << 8))
        let maxRaw = Int16(bitPattern: UInt16(data[2]) | (UInt16(data[3]) << 8))
        let incRaw = UInt16(data[4]) | (UInt16(data[5]) << 8)
        
        self.minResistance = Double(minRaw) * 0.1
        self.maxResistance = Double(maxRaw) * 0.1
        self.resistanceIncrement = Double(incRaw) * 0.1
    }
    
    func handleIndoorBikeData(data: Data, peripheral: DiscoveredPeripheral) {
        let result = SensorDataParser.parseIndoorBikeData(data: data)
        if let power = result.power { peripheral.cyclingPower = power }
        if let cadence = result.cadence { peripheral.cadence = cadence }
    }
    
    func resetControlState() {
        retryTask?.cancel()
        retryTask = nil
        isControlRequested = false
        isMachineStarted = false
        pendingPower = nil
        pendingResistance = nil
        controlRetryCount = 0
    }
    
    func handleControlPointResponse(data: Data, peripheral: any FTMSControlPointTransport) {
        guard data.count >= 3 else { return }
        let responseCode = data[0]
        let requestOpCode = data[1]
        let result = data[2]
        
        if responseCode == 0x80 { // Response Code
            switch requestOpCode {
            case 0x00: // Request Control
                if result == 0x01 { // Success
                    self.isControlRequested = true
                    self.controlRetryCount = 0
                    sendStartMachine(peripheral: peripheral)
                } else if result == 0x04 { // Operation Failed / Already Controlled
                    guard controlRetryCount < maxControlRetries else { return }
                    controlRetryCount += 1
                    sendResetMachine(peripheral: peripheral)
                    retryTask?.cancel()
                    let delay = retryDelay
                    retryTask = Task { [weak self, weak peripheral] in
                        try? await Task.sleep(for: delay)
                        guard !Task.isCancelled, let self, let peripheral, peripheral.isConnected else { return }
                        self.requestControl(peripheral: peripheral)
                    }
                }
            case 0x07: // Start or Resume
                if result == 0x01 {
                    self.isMachineStarted = true
                    processPendingCommands(peripheral: peripheral)
                } else if result == 0x05 { // Control Not Permitted
                    self.isControlRequested = false
                    self.isMachineStarted = false
                }
            case 0x04, 0x05: // Set Target Resistance / Set Target Power
                if result == 0x05 { // Control Not Permitted — re-acquire control on next command
                    self.isControlRequested = false
                    self.isMachineStarted = false
                }
            default:
                break
            }
        }
    }
    
    private func sendStartMachine(peripheral: any FTMSControlPointTransport) {
        guard peripheral.hasControlPoint else { return }
        peripheral.writeControlPoint(Data([0x07]))
    }
    
    private func sendResetMachine(peripheral: any FTMSControlPointTransport) {
        guard peripheral.hasControlPoint else { return }
        peripheral.writeControlPoint(Data([0x01]))
    }
    
    private func requestControl(peripheral: any FTMSControlPointTransport) {
        guard peripheral.hasControlPoint else { return }
        peripheral.writeControlPoint(Data([0x00]))
    }
    
    private func processPendingCommands(peripheral: any FTMSControlPointTransport) {
        if let pwr = pendingPower {
            pendingPower = nil
            setTargetPower(pwr, peripheral: peripheral)
        } else if let res = pendingResistance {
            pendingResistance = nil
            setResistanceLevel(res, peripheral: peripheral)
        }
    }
    
    /// Encodes FTMS OpCode 0x05 (Set Target Power) in little-endian watts.
    internal func encodeTargetPower(_ watts: Int) -> Data {
        var data = Data([0x05])
        let power = UInt16(max(0, min(watts, 4000)))
        data.append(UInt8(power & 0xFF))
        data.append(UInt8((power >> 8) & 0xFF))
        return data
    }
    
    /// Encodes FTMS OpCode 0x04 (Set Target Resistance Level) using the 2-byte signed 0.1-resolution payload verified on Stages SB20.
    internal func encodeResistanceLevel(_ level: Double) -> Data {
        var data = Data([0x04])
        let scaledLevel = minResistance + (maxResistance - minResistance) * (level / 100.0)
        let bounded = min(Double(Int16.max), max(Double(Int16.min), round(scaledLevel * 10.0)))
        let val = Int16(bounded)
        data.append(UInt8(UInt16(bitPattern: val) & 0xFF))
        data.append(UInt8((UInt16(bitPattern: val) >> 8) & 0xFF))
        return data
    }
    
    internal func queuePendingPower(_ watts: Int) {
        pendingPower = watts
        pendingResistance = nil
    }
    
    internal func queuePendingResistance(_ level: Double) {
        pendingResistance = level
        pendingPower = nil
    }
    
    func setTargetPower(_ watts: Int, peripheral: any FTMSControlPointTransport) {
        guard peripheral.hasControlPoint else { return }
        
        if !isControlRequested {
            queuePendingPower(watts)
            requestControl(peripheral: peripheral)
            return
        }
        
        if !isMachineStarted {
            queuePendingPower(watts)
            sendStartMachine(peripheral: peripheral)
            return
        }
        
        let data = encodeTargetPower(watts)
        peripheral.writeControlPoint(data)
    }
    
    func setResistanceLevel(_ level: Double, peripheral: any FTMSControlPointTransport) {
        guard peripheral.hasControlPoint else { return }
        
        if !isControlRequested {
            queuePendingResistance(level)
            requestControl(peripheral: peripheral)
            return
        }
        
        if !isMachineStarted {
            queuePendingResistance(level)
            sendStartMachine(peripheral: peripheral)
            return
        }
        
        let data = encodeResistanceLevel(level)
        peripheral.writeControlPoint(data)
    }
}
