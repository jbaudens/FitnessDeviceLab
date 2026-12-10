import Foundation

@MainActor
class PowerMeterHandler {
    private var lastCrankRevs: Int?
    private var lastCrankTime: Int?
    private var lastCrankChangeDate: Date?
    
    private var lastCSCRevs: Int?
    private var lastCSCTime: Int?
    private var lastCSCChangeDate: Date?
    
    /// Duration without a new crank revolution after which cadence drops to 0 RPM (coasting).
    internal let coastingTimeout: TimeInterval = 3.0
    
    /// BLE Cycling Power Control Point (0x2A66) OpCode 0x0C: Start Manual Offset Compensation (Zero-Offset Calibration).
    internal static let startManualZeroOffsetCommand = Data([0x0C])
    
    /// Parses a Cycling Power Control Point (0x2A66) indication/notification payload.
    /// Format: `[0x20 (Response Code), requestOpCode, responseValue, optional Int16 little-endian offset]`.
    internal func parseControlPointResponse(_ data: Data) -> CalibrationState? {
        guard data.count >= 3, data[0] == 0x20, data[1] == 0x0C else { return nil }
        switch data[2] {
        case 0x01: // Success
            if data.count >= 5 {
                let raw = UInt16(data[3]) | (UInt16(data[4]) << 8)
                let offset = Int(Int16(bitPattern: raw))
                return .succeeded(offset: offset)
            }
            return .succeeded(offset: nil)
        case 0x02:
            return .failed("Calibration not supported by this sensor")
        case 0x03:
            return .failed("Invalid calibration parameter")
        default:
            return .failed("Calibration failed — stop pedaling and retry")
        }
    }
    
    /// Resets differential crank tracking state (e.g., on peripheral disconnect).
    func reset() {
        lastCrankRevs = nil
        lastCrankTime = nil
        lastCrankChangeDate = nil
        lastCSCRevs = nil
        lastCSCTime = nil
        lastCSCChangeDate = nil
    }
    
    func handleCyclingPowerMeasurement(data: Data, peripheral: DiscoveredPeripheral) {
        let result = processCyclingPower(data: data)
        if let power = result.power { peripheral.cyclingPower = power }
        if let cadence = result.cadence { peripheral.cadence = cadence }
        if let balance = result.balance { peripheral.powerBalance = balance }
    }
    
    func handleCSCMeasurement(data: Data, peripheral: DiscoveredPeripheral) {
        if let cadence = processCSC(data: data) {
            peripheral.cadence = cadence
        }
    }
    
    /// Parses a Cycling Power Measurement packet and resolves wall-clock coasting timeout.
    internal func processCyclingPower(data: Data, now: Date = Date()) -> (power: Int?, cadence: Int?, balance: Double?) {
        let previousRevs = lastCrankRevs
        let result = SensorDataParser.parseCyclingPower(data: data, lastCrankRevs: lastCrankRevs, lastCrankTime: lastCrankTime)
        
        let resolvedCadence = resolveCadence(
            parsedCadence: result.cadence,
            previousRevs: previousRevs,
            currentRevs: result.crankRevs,
            lastChangeDate: &lastCrankChangeDate,
            now: now
        )
        
        self.lastCrankRevs = result.crankRevs
        self.lastCrankTime = result.crankTime
        
        return (result.power, resolvedCadence, result.balance)
    }
    
    /// Parses a Cycling Speed and Cadence (CSC) packet and resolves wall-clock coasting timeout.
    internal func processCSC(data: Data, now: Date = Date()) -> Int? {
        let previousRevs = lastCSCRevs
        let result = SensorDataParser.parseCSC(data: data, lastCrankRevs: lastCSCRevs, lastCrankTime: lastCSCTime)
        
        let resolvedCadence = resolveCadence(
            parsedCadence: result.cadence,
            previousRevs: previousRevs,
            currentRevs: result.crankRevs,
            lastChangeDate: &lastCSCChangeDate,
            now: now
        )
        
        self.lastCSCRevs = result.crankRevs
        self.lastCSCTime = result.crankTime
        
        return resolvedCadence
    }
    
    private func resolveCadence(
        parsedCadence: Int?,
        previousRevs: Int?,
        currentRevs: Int?,
        lastChangeDate: inout Date?,
        now: Date
    ) -> Int? {
        guard let currentRevs else { return parsedCadence }
        
        if previousRevs == nil || currentRevs != previousRevs {
            lastChangeDate = now
            return parsedCadence
        }
        
        if let parsedCadence {
            return parsedCadence
        }
        
        if let lastChange = lastChangeDate, now.timeIntervalSince(lastChange) >= coastingTimeout {
            return 0
        }
        
        return nil
    }
}
