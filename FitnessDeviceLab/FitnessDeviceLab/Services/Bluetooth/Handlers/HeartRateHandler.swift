import Foundation

@MainActor
class HeartRateHandler {
    /// Upper bound on queued RR intervals so idle connected sensors do not accumulate unbounded memory.
    internal let maxBufferedRRIntervals = 32
    
    func handleMeasurement(data: Data, peripheral: DiscoveredPeripheral) {
        applyMeasurement(data: data, heartRate: &peripheral.heartRate, rrBuffer: &peripheral.latestRRIntervals)
    }
    
    internal func applyMeasurement(data: Data, heartRate: inout Int?, rrBuffer: inout [Double]) {
        let result = SensorDataParser.parseHeartRate(data: data)
        if let hr = result.hr {
            heartRate = hr
        }
        if !result.rrIntervals.isEmpty {
            rrBuffer.append(contentsOf: result.rrIntervals)
            if rrBuffer.count > maxBufferedRRIntervals {
                rrBuffer.removeFirst(rrBuffer.count - maxBufferedRRIntervals)
            }
        }
    }
}
