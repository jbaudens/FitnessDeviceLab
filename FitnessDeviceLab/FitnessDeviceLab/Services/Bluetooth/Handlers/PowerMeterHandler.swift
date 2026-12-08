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
