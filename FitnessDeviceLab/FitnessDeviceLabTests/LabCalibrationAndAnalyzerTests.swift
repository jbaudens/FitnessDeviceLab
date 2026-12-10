import Testing
import Foundation
@testable import FitnessDeviceLab

@Suite("Lab Calibration, PowerMatch & Dual Analyzer")
@MainActor
struct LabCalibrationAndAnalyzerTests {
    
    // MARK: - BLE Zero-Offset Calibration (0x2A66)
    
    @Test func powerMeterHandlerParsesCalibrationResponsesAndSimulatedPeripheralCalibrates() {
        let handler = PowerMeterHandler()
        
        // Success with signed 16-bit offset = 512 (0x0200 little-endian)
        let successPacket = Data([0x20, 0x0C, 0x01, 0x00, 0x02])
        #expect(handler.parseControlPointResponse(successPacket) == .succeeded(offset: 512))
        
        // Success with negative signed offset = -12 (0xFFF4)
        let negBits = UInt16(bitPattern: Int16(-12))
        let negPacket = Data([0x20, 0x0C, 0x01, UInt8(negBits & 0xFF), UInt8((negBits >> 8) & 0xFF)])
        #expect(handler.parseControlPointResponse(negPacket) == .succeeded(offset: -12))
        
        // OpCode not supported (0x02) & operation failed (0x04)
        if case .failed = handler.parseControlPointResponse(Data([0x20, 0x0C, 0x02])) {
            // expected
        } else {
            Issue.record("Expected failed state for unsupported calibration")
        }
        if case .failed = handler.parseControlPointResponse(Data([0x20, 0x0C, 0x04])) {
            // expected
        } else {
            Issue.record("Expected failed state for failed calibration")
        }
        
        // Simulated peripheral calibration flow
        let sim = SimulatedPeripheral(name: "Sim PM", settings: MockSettingsProvider(), autoStart: false)
        sim.isConnected = true
        #expect(sim.supportsCalibration == true)
        sim.requestZeroOffsetCalibration()
        #expect(sim.calibrationState == .succeeded(offset: 512))
    }
    
    // MARK: - Closed-Loop PowerMatch Controller
    
    @Test func powerMatchAdaptsSmoothlyFreezesWhenCoastingAndIgnoresSameDevice() {
        let controller = PowerMatchController()
        
        // Same device (trainer == power meter) -> inactive, passes target through unchanged
        let sameDeviceCmd = controller.adjustTarget(
            prescribedWatts: 250,
            externalPowerWatts: 235,
            cadenceRPM: 90,
            isExternalMeterDistinctFromTrainer: false,
            isEnabled: true
        )
        #expect(sameDeviceCmd == 250)
        #expect(controller.isActive == false)
        
        // External pedals consistently read 12W low -> controller ramps trainer offset upward smoothly
        var commanded = 250
        for _ in 0..<8 {
            commanded = controller.adjustTarget(
                prescribedWatts: 250,
                externalPowerWatts: 238,
                cadenceRPM: 90,
                isExternalMeterDistinctFromTrainer: true,
                isEnabled: true
            )
        }
        #expect(controller.isActive == true)
        #expect(commanded > 255)
        #expect(controller.currentOffsetWatts > 0 && controller.currentOffsetWatts <= 40)
        
        // Coasting (cadence < 40) freezes offset without unwinding or surging
        let offsetBeforeCoast = controller.currentOffsetWatts
        _ = controller.adjustTarget(
            prescribedWatts: 250,
            externalPowerWatts: 0,
            cadenceRPM: 0,
            isExternalMeterDistinctFromTrainer: true,
            isEnabled: true
        )
        #expect(controller.currentOffsetWatts == offsetBeforeCoast)
    }
    
    // MARK: - Lab-Grade Dual Power Comparison (Bias, RMSE, R², Auto-Align & CSV)
    
    @Test func dualAnalyzerComputesSignedBiasRegressionOptimalTimeShiftAndCSV() {
        let start = Date(timeIntervalSince1970: 1_710_792_000)
        // Set A has a ramp + interval; Set B reads 10W lower AND is lagged by 2 seconds
        var pointsA: [Trackpoint] = []
        var pointsB: [Trackpoint] = []
        for i in 0..<60 {
            let truePower = (i >= 20 && i < 40) ? 300 : 150
            pointsA.append(Trackpoint(time: start.addingTimeInterval(Double(i)), power: truePower))
            // Lagged by +2s (so shifting B by -2s aligns it!) and biased -10W
            pointsB.append(Trackpoint(time: start.addingTimeInterval(Double(i + 2)), power: truePower - 10))
        }
        
        let bestShift = PowerComparisonEngine.findOptimalTimeShift(pointsA: pointsA, pointsB: pointsB)
        #expect(bestShift == -2)
        
        let aligned = PowerComparisonEngine.alignAndCompare(pointsA: pointsA, pointsB: pointsB, timeShiftSeconds: bestShift)
        let summary = PowerComparisonEngine.summarize(points: aligned)
        
        // Signed bias: Set A is +10W higher than Set B
        #expect(abs(summary.meanBias - 10.0) < 0.2)
        #expect(summary.meanBiasPercent > 4.0)
        #expect(abs(summary.rmse - 10.0) < 0.2)
        #expect(summary.rSquared > 0.99)
        #expect(abs(summary.slope - 1.0) < 0.02)
        
        // CSV export contains header + aligned rows
        let csv = PowerComparisonEngine.exportCSV(points: aligned)
        let lines = csv.split(separator: "\n")
        #expect(lines.first == "elapsed_s,timestamp,power_a_w,power_b_w,delta_w,percent_delta")
        #expect(lines.count == aligned.count + 1)
    }
}
