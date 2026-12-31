import Testing
import Foundation
@testable import FitnessDeviceLab

struct LogicTests {

    @Test func testHeartRateParsing() async throws {
        // Flag 0x10 means RR intervals present, 0x01 means UInt16 HR
        // Data: [Flags, HR_Low, HR_High, RR_Low, RR_High]
        let data = Data([0x10, 0x4B, 0xFF, 0x03]) // 75 bpm, 1 RR interval (1023 / Constants.BLE.bleTimeResolution)
        let result = SensorDataParser.parseHeartRate(data: data)
        
        #expect(result.hr == 75)
        #expect(result.rrIntervals.count == 1)
        #expect(abs(result.rrIntervals[0] - (1023.0 / Constants.BLE.bleTimeResolution)) < 0.001)
    }
    
    @Test func testCyclingPowerParsing() async throws {
        // Flags: 0x0020 (Cadence present)
        // Data: [FlagsLow, FlagsHigh, PowerLow, PowerHigh, CrankRevsLow, CrankRevsHigh, CrankTimeLow, CrankTimeHigh]
        let data1 = Data([0x20, 0x00, 0xC8, 0x00, 0x01, 0x00, 0x00, 0x04]) // 200W, 1 rev, 1024 time (1s)
        let r1 = SensorDataParser.parseCyclingPower(data: data1, lastCrankRevs: 0, lastCrankTime: 0)
        
        #expect(r1.power == 200)
        #expect(r1.cadence == 60) // 1 rev in 1 second = 60 rpm
        #expect(r1.crankRevs == 1)
        #expect(r1.crankTime == 1024)
        
        // Test stop (time diff > 2048)
        let data2 = Data([0x20, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x10]) // 0W, same revs, 4096 time
        let r2 = SensorDataParser.parseCyclingPower(data: data2, lastCrankRevs: 1, lastCrankTime: 1024)
        #expect(r2.cadence == 0)
    }
    
    @Test func testIndoorBikeDataParsing() async throws {
        // Flags: 0x0044 (Instantaneous Cadence + Instantaneous Power)
        // [FlagsL, FlagsH, SpeedL, SpeedH, CadenceL, CadenceH, PowerL, PowerH]
        // But Speed is only present if Bit 0 is 0. 0x0044 Bit 0 is 0.
        let data = Data([0x44, 0x00, 0x00, 0x00, 0xB4, 0x00, 0x2C, 0x01]) 
        // Cadence: 180 / 2 = 90
        // Power: 300
        
        let result = SensorDataParser.parseIndoorBikeData(data: data)
        #expect(result.power == 300)
        #expect(result.cadence == 90)
    }
    
    @Test func testPhysicsUtilities() async throws {
        let p1 = PhysicsUtilities.estimateSpeed(power: 0, totalWeight: 80)
        #expect(p1 == 0)
        
        let p2 = PhysicsUtilities.estimateSpeed(power: 200, totalWeight: 80)
        // 200W for 80kg (bike+rider) should be roughly 32-35 km/h (9-10 m/s)
        #expect(p2 > 8.0)
        #expect(p2 < 11.0)
        
        let p3 = PhysicsUtilities.estimateSpeed(power: 400, totalWeight: 80)
        #expect(p3 > p2)
    }
    
    @MainActor
    @Test func testSpeedInertiaConvergesCoastsAndResetsCleanly() {
        let totalWeight = 87.0 + Constants.Physics.defaultBikeWeight
        let steady200 = PhysicsUtilities.estimateSpeed(power: 200, totalWeight: totalWeight)
        
        // 1. Launching from 0 W -> 200 W accelerates smoothly rather than teleporting to steady-state in 1s
        let after1s = PhysicsUtilities.stepSpeed(currentSpeed: 0, power: 200, totalWeight: totalWeight, dt: 1.0)
        #expect(after1s > 0.5)
        #expect(after1s < steady200 * 0.5)
        
        // 2. Holding 200 W converges closely to steady-state estimateSpeed (~33.6 km/h)
        var v = 0.0
        for _ in 0..<180 {
            v = PhysicsUtilities.stepSpeed(currentSpeed: v, power: 200, totalWeight: totalWeight, dt: 1.0)
        }
        #expect(abs(v - steady200) < 0.05)
        
        // 3. Brief coasting (0 W for 2s) decays gradually instead of dropping immediately to 0
        let coast1s = PhysicsUtilities.stepSpeed(currentSpeed: steady200, power: 0, totalWeight: totalWeight, dt: 1.0)
        let coast2s = PhysicsUtilities.stepSpeed(currentSpeed: coast1s, power: 0, totalWeight: totalWeight, dt: 1.0)
        #expect(coast1s < steady200)
        #expect(coast2s < coast1s)
        #expect(coast2s > steady200 * 0.85)
        
        // 4. Extended coasting comes cleanly to 0.0 m/s
        var coastV = steady200
        for _ in 0..<180 {
            coastV = PhysicsUtilities.stepSpeed(currentSpeed: coastV, power: 0, totalWeight: totalWeight, dt: 1.0)
        }
        #expect(coastV == 0.0)
        
        // 5. SessionRecorder preserves inertia across pulses and zeroes on resetSpeed()
        let settings = MockSettingsProvider()
        settings.userWeight = 87.0
        let recorder = SessionRecorder(settings: settings)
        let trainer = MockTrainer()
        trainer.cyclingPower = 200
        recorder.powerSource = PowerSensor(peripheral: trainer)
        recorder.isRecording = true
        
        let t0 = Date()
        for i in 0..<20 {
            recorder.pulse(time: t0.addingTimeInterval(Double(i)), altitude: 0, rrIntervals: [], lapStartTime: t0)
        }
        let speedBeforeCoast = recorder.engine.currentSpeed ?? 0
        #expect(speedBeforeCoast > 5.0)
        
        // Drop power to 0 W for 1s: momentum carries speed forward rather than snapping to 0
        trainer.cyclingPower = 0
        recorder.pulse(time: t0.addingTimeInterval(20), altitude: 0, rrIntervals: [], lapStartTime: t0)
        let speedDuringCoast = recorder.engine.currentSpeed ?? 0
        #expect(speedDuringCoast > 4.0)
        #expect(speedDuringCoast < speedBeforeCoast)
        
        // Pausing resets speed cleanly to zero
        recorder.resetSpeed()
        #expect(recorder.engine.currentSpeed == 0.0)
    }
    
    @Test func testHRVWindowing() async throws {
        let now = Date()
        var beats: [Beat] = []
        
        // 1. Create 60 seconds of steady beats (1 per second)
        for i in 0..<60 {
            beats.append(Beat(time: now.addingTimeInterval(Double(i)), rr: 1.0))
        }
        
        // 2. Add a 30 second gap
        let gapTime = now.addingTimeInterval(90)
        
        // 3. Add another 60 seconds of beats (total wall clock time = 150s)
        for i in 0..<60 {
            beats.append(Beat(time: gapTime.addingTimeInterval(Double(i)), rr: 1.0))
        }
        
        // Window size is 120s. 
        // Latest time is now + 150s.
        // Start time should be now + 30s.
        // Beats from 0-60 include: 30-60 (30 beats)
        // Gap: 60-90 (0 beats)
        // Beats from 90-150 (60 beats)
        // Expected total beats in window: 30 + 60 = 90
        
        let config = HRVConfig(windowSizeSeconds: 120, stepSizeSeconds: 5, artifactCorrectionThreshold: 0.2, mode: .exercise)
        let metrics = HRVEngine.calculateMetrics(beats: beats, config: config)
        
        // We can't easily check N inside, but we can verify it calculated something
        #expect(metrics.avnn != nil)
        #expect(metrics.avnn == 1000.0) // Average of 1.0s RR
    }
    
    // MARK: - Edge Cases & Rollovers
    
    @Test func testSensorDataParserMalformedPackets() async throws {
        // 1. Heart Rate - Missing RR interval bytes despite flag
        let hrData = Data([0x10, 0x4B, 0xFF]) // 0x10 means RR present, but only 1 byte of RR is provided
        let hrResult = SensorDataParser.parseHeartRate(data: hrData)
        #expect(hrResult.hr == 75)
        #expect(hrResult.rrIntervals.isEmpty == true) // Should gracefully fail to parse the truncated RR
        
        // 2. Power - Missing crank data despite flag
        let pwrData = Data([0x20, 0x00, 0xC8, 0x00, 0x01, 0x00]) // 0x20 means Cadence present, but missing CrankTime bytes
        let pwrResult = SensorDataParser.parseCyclingPower(data: pwrData, lastCrankRevs: 0, lastCrankTime: 0)
        #expect(pwrResult.power == 200)
        #expect(pwrResult.cadence == nil) // Should gracefully fail to parse cadence
        
        // 3. Indoor Bike - Missing bytes
        let ibdData = Data([0x44, 0x00, 0x00, 0x00, 0xB4, 0x00, 0x2C]) // Missing high byte of Power
        let ibdResult = SensorDataParser.parseIndoorBikeData(data: ibdData)
        #expect(ibdResult.power == nil) // Should not crash
        #expect(ibdResult.cadence == 90) // Cadence was parsed before the truncation
    }
    
    @Test func testSensorDataParserRollovers() async throws {
        // Test 16-bit integer rollover for Crank Revolutions and Time
        // Max UInt16 is 65535
        
        let lastRevs = 65530
        let lastTime = 65500
        
        // New values rolled over past zero
        // Revs: 65530 -> 65535, 0, 1, 2, 3 (Delta = 9)
        // Time: 65500 -> 65535, 0 ... 1000 (Delta = 1036) -> ~1 second
        let currentRevs = 3
        let currentTime = 1000
        
        // Flags: 0x0020 (Cadence present), Power: 200W
        let data = Data([
            0x20, 0x00, // Flags
            0xC8, 0x00, // Power
            UInt8(currentRevs & 0xFF), UInt8((currentRevs >> 8) & 0xFF), // Revs Low, High
            UInt8(currentTime & 0xFF), UInt8((currentTime >> 8) & 0xFF)  // Time Low, High
        ])
        
        let result = SensorDataParser.parseCyclingPower(data: data, lastCrankRevs: lastRevs, lastCrankTime: lastTime)
        
        #expect(result.power == 200)
        #expect(result.crankRevs == 3)
        #expect(result.crankTime == 1000)
        
        // RPM = (9 revs / (1036 / 1024 seconds)) * 60
        // RPM = (9 / 1.0117) * 60 = 8.89 * 60 = 533.5 -> 534
        #expect(result.cadence == 534) 
    }
    
    @Test func testIndoorBikeDataNegativePowerArtifact() async throws {
        // Some trainers send negative power during coasting due to SInt16 wrap bugs.
        // Bit 0 (0x0001) = More Data (Instantaneous Speed NOT present), Bit 6 (0x0040) = Instantaneous Power present.
        let flags: UInt16 = 0x0041
        let negativePower: Int16 = -50 // 0xFFCE
        let negativeData = Data([
            UInt8(flags & 0xFF), UInt8((flags >> 8) & 0xFF),
            UInt8(UInt16(bitPattern: negativePower) & 0xFF), UInt8((UInt16(bitPattern: negativePower) >> 8) & 0xFF)
        ])
        
        let negativeResult = SensorDataParser.parseIndoorBikeData(data: negativeData)
        #expect(negativeResult.power == nil) // App ignores negative power artifacts
        
        // Verify the same flags layout decodes positive power properly (prevents truncation false-positives)
        let positivePower: Int16 = 250
        let positiveData = Data([
            UInt8(flags & 0xFF), UInt8((flags >> 8) & 0xFF),
            UInt8(UInt16(bitPattern: positivePower) & 0xFF), UInt8((UInt16(bitPattern: positivePower) >> 8) & 0xFF)
        ])
        let positiveResult = SensorDataParser.parseIndoorBikeData(data: positiveData)
        #expect(positiveResult.power == 250)
    }
}
