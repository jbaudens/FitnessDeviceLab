import Testing
import Foundation
import CoreBluetooth
@testable import FitnessDeviceLab

@MainActor
struct BluetoothAndFTMSTests {
    
    // MARK: - SensorDataParser
    
    @Test func testCyclingPowerWithAccumulatedTorqueParsesCadence() {
        // Flags: Bit 2 (0x0004) Accumulated Torque Present (2 bytes uint16)
        //      + Bit 5 (0x0020) Crank Revolution Data Present (4 bytes)
        let data = Data([
            0x24, 0x00, // Flags: 0x0024
            0xFA, 0x00, // Instantaneous Power: 250W
            0x10, 0x00, // Accumulated Torque (2 bytes per GATT CPS spec)
            0x02, 0x00, // Cumulative Crank Revolutions: 2
            0x00, 0x04  // Last Crank Event Time: 1024 (1.0s)
        ])
        
        let result = SensorDataParser.parseCyclingPower(data: data, lastCrankRevs: 1, lastCrankTime: 0)
        #expect(result.power == 250)
        #expect(result.cadence == 60)
        #expect(result.crankRevs == 2)
        #expect(result.crankTime == 1024)
    }
    
    @Test func testCyclingPowerNegativeSignedPowerFiltered() {
        // CPS 0x2A63 Instantaneous Power is signed SInt16; -50W (0xFFCE) must not decode as 65486W.
        let negativeBits = UInt16(bitPattern: Int16(-50))
        let negativeData = Data([
            0x00, 0x00,
            UInt8(negativeBits & 0xFF), UInt8((negativeBits >> 8) & 0xFF)
        ])
        let negativeResult = SensorDataParser.parseCyclingPower(data: negativeData, lastCrankRevs: nil, lastCrankTime: nil)
        #expect(negativeResult.power == nil)
        
        let zeroData = Data([0x00, 0x00, 0x00, 0x00])
        let zeroResult = SensorDataParser.parseCyclingPower(data: zeroData, lastCrankRevs: nil, lastCrankTime: nil)
        #expect(zeroResult.power == 0)
        
        let positiveData = Data([0x00, 0x00, 0xFA, 0x00])
        let positiveResult = SensorDataParser.parseCyclingPower(data: positiveData, lastCrankRevs: nil, lastCrankTime: nil)
        #expect(positiveResult.power == 250)
    }
    
    @Test func testHeartRateTruncatedUInt16ReturnsNil() {
        // Flags 0x01 indicates 16-bit HR (needs at least 3 bytes), but only 2 bytes are present.
        let truncated = Data([0x01, 0x4B])
        let truncatedResult = SensorDataParser.parseHeartRate(data: truncated)
        #expect(truncatedResult.hr == nil)
        #expect(truncatedResult.rrIntervals.isEmpty)
        
        // Valid 16-bit HR: 0x0110 = 272 bpm
        let valid16 = Data([0x01, 0x10, 0x01])
        let validResult = SensorDataParser.parseHeartRate(data: valid16)
        #expect(validResult.hr == 272)
    }
    
    // MARK: - PowerMeterHandler Coasting Timeout
    
    @Test func testPowerMeterHandlerCoastingDropsCadenceToZeroForCPS() {
        let handler = PowerMeterHandler()
        let t0 = Date(timeIntervalSince1970: 1_000)
        
        // Packet 1: baseline crank state (1 rev, time 1024)
        let p1 = Data([0x20, 0x00, 0xC8, 0x00, 0x01, 0x00, 0x00, 0x04])
        let r1 = handler.processCyclingPower(data: p1, now: t0)
        #expect(r1.power == 200)
        #expect(r1.cadence == nil)
        
        // Packet 2 (+1s): 2 revs, time 2048 -> 60 RPM
        let p2 = Data([0x20, 0x00, 0xC8, 0x00, 0x02, 0x00, 0x00, 0x08])
        let r2 = handler.processCyclingPower(data: p2, now: t0.addingTimeInterval(1.0))
        #expect(r2.cadence == 60)
        
        // Rider stops pedaling: sensor repeats identical crank revs & crank event time
        let r3 = handler.processCyclingPower(data: p2, now: t0.addingTimeInterval(2.0))
        #expect(r3.cadence == nil) // 1s elapsed < 3s coasting timeout
        
        let r4 = handler.processCyclingPower(data: p2, now: t0.addingTimeInterval(3.5))
        #expect(r4.cadence == nil) // 2.5s elapsed < 3s coasting timeout
        
        let r5 = handler.processCyclingPower(data: p2, now: t0.addingTimeInterval(4.0))
        #expect(r5.cadence == 0) // 3.0s elapsed -> coasting detected
        
        // After reset(), stale crank tracking is cleared
        handler.reset()
        let r6 = handler.processCyclingPower(data: p2, now: t0.addingTimeInterval(5.0))
        #expect(r6.cadence == nil)
    }
    
    @Test func testPowerMeterHandlerCoastingDropsCadenceToZeroForCSC() {
        let handler = PowerMeterHandler()
        let t0 = Date(timeIntervalSince1970: 2_000)
        
        // Flags 0x02: Crank Revolution Data Present
        let p1 = Data([0x02, 0x01, 0x00, 0x00, 0x04])
        #expect(handler.processCSC(data: p1, now: t0) == nil)
        
        let p2 = Data([0x02, 0x02, 0x00, 0x00, 0x08])
        #expect(handler.processCSC(data: p2, now: t0.addingTimeInterval(1.0)) == 60)
        
        // Unchanged crank packet before timeout
        #expect(handler.processCSC(data: p2, now: t0.addingTimeInterval(2.5)) == nil)
        
        // Unchanged crank packet at 3.0s coasting threshold
        #expect(handler.processCSC(data: p2, now: t0.addingTimeInterval(4.0)) == 0)
    }
    
    // MARK: - HeartRateHandler RR Buffering
    
    @Test func testHeartRateHandlerAppendsAndCapsRRIntervals() {
        let handler = HeartRateHandler()
        var hr: Int? = nil
        var rrBuffer: [Double] = []
        
        // Packet 1: 75 bpm, 1 RR interval (1024 -> 1.0s)
        let packet1 = Data([0x10, 0x4B, 0x00, 0x04])
        handler.applyMeasurement(data: packet1, heartRate: &hr, rrBuffer: &rrBuffer)
        #expect(hr == 75)
        #expect(rrBuffer.count == 1)
        
        // Packet 2: 76 bpm, 2 RR intervals (512 -> 0.5s, 768 -> 0.75s) — must append, not overwrite
        let packet2 = Data([0x10, 0x4C, 0x00, 0x02, 0x00, 0x03])
        handler.applyMeasurement(data: packet2, heartRate: &hr, rrBuffer: &rrBuffer)
        #expect(hr == 76)
        #expect(rrBuffer.count == 3)
        #expect(abs(rrBuffer[0] - 1.0) < 0.001)
        #expect(abs(rrBuffer[1] - 0.5) < 0.001)
        #expect(abs(rrBuffer[2] - 0.75) < 0.001)
        
        // Truncated 16-bit packet must preserve last valid HR
        let malformed = Data([0x01, 0x50])
        handler.applyMeasurement(data: malformed, heartRate: &hr, rrBuffer: &rrBuffer)
        #expect(hr == 76)
        
        // Flooding packets without draining must cap at maxBufferedRRIntervals
        for i in 1...40 {
            let rrTicks = UInt16(500 + i)
            let p = Data([0x10, 0x50, UInt8(rrTicks & 0xFF), UInt8((rrTicks >> 8) & 0xFF)])
            handler.applyMeasurement(data: p, heartRate: &hr, rrBuffer: &rrBuffer)
        }
        #expect(rrBuffer.count == handler.maxBufferedRRIntervals)
        let expectedLast = Double(540) / Constants.BLE.bleTimeResolution
        #expect(abs((rrBuffer.last ?? 0) - expectedLast) < 0.001)
    }
    
    // MARK: - Capabilities
    
    @Test func testCadenceSensorAcceptsDedicatedCSCCapabilityBeforeFirstReading() {
        let cscOnly = MockTrainer()
        cscOnly.capabilities = [.cadence]
        cscOnly.cadence = nil
        
        let sensor = CadenceSensor(peripheral: cscOnly)
        #expect(sensor != nil)
        #expect(sensor?.id == cscOnly.id)
        
        let hrOnly = MockTrainer()
        hrOnly.capabilities = [.heartRate]
        hrOnly.cadence = nil
        #expect(CadenceSensor(peripheral: hrOnly) == nil)
    }
    
    // MARK: - FTMSHandler Features, State, and Stages SB20 Payload Regression
    
    @Test func testFTMSParseFeaturesMatchesFTMSv1Table44() {
        let handler = FTMSHandler()
        
        // Helper to build an 8-byte 0x2ACC Fitness Machine Feature payload
        func featurePacket(targetFeatures: UInt32) -> Data {
            Data([
                0x00, 0x00, 0x00, 0x00,
                UInt8(targetFeatures & 0xFF),
                UInt8((targetFeatures >> 8) & 0xFF),
                UInt8((targetFeatures >> 16) & 0xFF),
                UInt8((targetFeatures >> 24) & 0xFF)
            ])
        }
        
        // Stages SB20-style flags: Resistance (0x0004) + Power (0x0008) + Simulation (0x2000)
        handler.parseFeatures(data: featurePacket(targetFeatures: 0x200C))
        #expect(handler.supportsResistanceControl == true)
        #expect(handler.supportsPowerControl == true)
        #expect(handler.supportsSimulationControl == true)
        
        // Power + Simulation trainer without Inclination bit (0x0002) or Resistance (0x0004)
        handler.parseFeatures(data: featurePacket(targetFeatures: 0x2008))
        #expect(handler.supportsResistanceControl == false)
        #expect(handler.supportsPowerControl == true)
        #expect(handler.supportsSimulationControl == true)
        
        // Resistance-only trainer (Bit 2 = 0x0004)
        handler.parseFeatures(data: featurePacket(targetFeatures: 0x0004))
        #expect(handler.supportsResistanceControl == true)
        #expect(handler.supportsPowerControl == false)
        #expect(handler.supportsSimulationControl == false)
        
        // Speed (Bit 0) + Inclination (Bit 1) only — must NOT set resistance, power, or simulation
        handler.parseFeatures(data: featurePacket(targetFeatures: 0x0003))
        #expect(handler.supportsResistanceControl == false)
        #expect(handler.supportsPowerControl == false)
        #expect(handler.supportsSimulationControl == false)
    }
    
    @Test func testFTMSStagesSB20PayloadEncodingRegression() {
        let handler = FTMSHandler()
        
        // OpCode 0x05 (Set Target Power): [0x05, low, high] little-endian watts
        #expect(handler.encodeTargetPower(250) == Data([0x05, 0xFA, 0x00]))
        #expect(handler.encodeTargetPower(-10) == Data([0x05, 0x00, 0x00]))
        #expect(handler.encodeTargetPower(5000) == Data([0x05, 0xA0, 0x0F])) // Clamped at 4000W
        
        // OpCode 0x04 (Set Target Resistance Level): 3-byte Stages SB20 payload
        // Default range 0...100 -> 50% scales to 50.0 -> Int16(500) = 0x01F4 -> [0x04, 0xF4, 0x01]
        #expect(handler.encodeResistanceLevel(50.0) == Data([0x04, 0xF4, 0x01]))
        #expect(handler.encodeResistanceLevel(0.0) == Data([0x04, 0x00, 0x00]))
        #expect(handler.encodeResistanceLevel(100.0) == Data([0x04, 0xE8, 0x03])) // 1000 = 0x03E8
        
        // With parsed 0x2AD6 Supported Resistance Level Range (-10.0 to 100.0, step 0.1)
        let minRaw = UInt16(bitPattern: Int16(-100)) // -10.0
        let maxRaw = UInt16(bitPattern: Int16(1000)) // 100.0
        let incRaw = UInt16(1) // 0.1
        let rangePacket = Data([
            UInt8(minRaw & 0xFF), UInt8((minRaw >> 8) & 0xFF),
            UInt8(maxRaw & 0xFF), UInt8((maxRaw >> 8) & 0xFF),
            UInt8(incRaw & 0xFF), UInt8((incRaw >> 8) & 0xFF)
        ])
        handler.parseResistanceRange(data: rangePacket)
        #expect(abs(handler.minResistance - (-10.0)) < 0.001)
        #expect(abs(handler.maxResistance - 100.0) < 0.001)
        #expect(abs(handler.resistanceIncrement - 0.1) < 0.001)
        
        // At 0%, scaledLevel = -10.0 -> Int16(-100) = 0xFF9C -> [0x04, 0x9C, 0xFF]
        #expect(handler.encodeResistanceLevel(0.0) == Data([0x04, 0x9C, 0xFF]))
    }
    
    @Test func testFTMSPendingQueueMutuallyExclusiveAndResetControlState() {
        let handler = FTMSHandler()
        
        handler.queuePendingPower(220)
        #expect(handler.pendingPower == 220)
        #expect(handler.pendingResistance == nil)
        
        // Switching to resistance while handshake is pending clears pending power
        handler.queuePendingResistance(35.0)
        #expect(handler.pendingResistance == 35.0)
        #expect(handler.pendingPower == nil)
        
        // Switching back to power clears pending resistance
        handler.queuePendingPower(180)
        #expect(handler.pendingPower == 180)
        #expect(handler.pendingResistance == nil)
        
        handler.isControlRequested = true
        handler.isMachineStarted = true
        handler.controlRetryCount = 2
        
        handler.resetControlState()
        #expect(handler.isControlRequested == false)
        #expect(handler.isMachineStarted == false)
        #expect(handler.pendingPower == nil)
        #expect(handler.pendingResistance == nil)
        #expect(handler.controlRetryCount == 0)
    }
    
    // MARK: - BluetoothManager Scan Pruning & Simulation Lifecycle
    
    @Test func testRealBluetoothDriverScanPreservesConnectedAndPendingPeripherals() {
        let driver = RealBluetoothDriver()
        
        let connected = MockTrainer()
        connected.isConnected = true
        
        let connecting = MockTrainer()
        connecting.isConnected = false
        
        let staleDisconnected = MockTrainer()
        staleDisconnected.isConnected = false
        
        driver.peripherals = [connected, connecting, staleDisconnected]
        driver.pendingConnectionIDs.insert(connecting.id)
        
        driver.pruneUnconnectedPeripherals()
        
        let remainingIDs = Set(driver.peripherals.map(\.id))
        #expect(remainingIDs.contains(connected.id))
        #expect(remainingIDs.contains(connecting.id))
        #expect(!remainingIDs.contains(staleDisconnected.id))
    }
    
    @Test func testRealBluetoothDriverConnectionTimeoutClearsPendingStateAndReportsError() async {
        let driver = RealBluetoothDriver(connectionTimeout: .milliseconds(25))
        let vector = MockTrainer(name: "Vector 3")
        vector.isConnected = false
        driver.peripherals = [vector]
        driver.pendingConnectionIDs.insert(vector.id)
        
        var reportedError: AppError.BluetoothError?
        var updateCount = 0
        driver.onError = { reportedError = $0 }
        driver.onUpdate = { updateCount += 1 }
        
        let timeoutTask = driver.scheduleConnectionTimeout(for: vector.id, name: vector.name)
        await timeoutTask.value
        
        #expect(!driver.pendingConnectionIDs.contains(vector.id))
        #expect(updateCount >= 1)
        if case .connectionFailed(let name) = reportedError {
            #expect(name == "Vector 3")
        } else {
            Issue.record("Expected connectionFailed error after timeout")
        }
    }
    
    @Test func testDevicesViewModelToggleCancelsInFlightConnectingPeripheral() {
        let settings = MockSettingsProvider()
        let driver = MockBluetoothDriver(state: .poweredOn)
        let manager = BluetoothManager(settings: settings, errorManager: ErrorManager(), driver: driver)
        let vm = DevicesViewModel(bluetoothManager: manager)
        
        let vector = MockTrainer(name: "Vector 3")
        vector.isConnected = false
        driver.peripherals = [vector]
        driver.onUpdate?()
        
        // First tap initiates connection
        vm.toggleConnection(for: vector)
        #expect(vm.isConnecting(vector) == true)
        #expect(driver.connectedPeripheralIDs == [vector.id])
        
        // Second tap while still connecting cancels the hung connection attempt
        vm.toggleConnection(for: vector)
        #expect(vm.isConnecting(vector) == false)
        #expect(driver.disconnectedPeripheralIDs == [vector.id])
    }
    
    @Test func testRemoveSimulatedDeviceDisconnectsAndRemoves() {
        let settings = MockSettingsProvider()
        let errorManager = ErrorManager()
        let manager = BluetoothManager(settings: settings, errorManager: errorManager, driver: MockBluetoothDriver())
        
        manager.addSimulatedDevice(name: "Sim Bike")
        guard let sim = manager.peripherals.first as? SimulatedPeripheral else {
            Issue.record("Expected simulated peripheral to be added")
            return
        }
        
        manager.connect(peripheral: sim)
        #expect(sim.isConnected == true)
        
        manager.removeSimulatedDevice(id: sim.id)
        #expect(sim.isConnected == false)
        #expect(!manager.peripherals.contains(where: { $0.id == sim.id }))
    }
    
    // MARK: - FTMS Handshake, Retries & Control-Lost Recovery
    
    @Test func testFTMSPowerHandshakeSequenceFlushesPendingTargetPower() {
        let handler = FTMSHandler(retryDelay: .milliseconds(5))
        let transport = MockFTMSControlPointTransport()
        
        // Command before control acquired -> queues power and requests control (0x00)
        handler.setTargetPower(250, peripheral: transport)
        #expect(handler.pendingPower == 250)
        #expect(transport.writtenPayloads == [Data([0x00])])
        
        // Trainer acknowledges Request Control (0x80, 0x00, 0x01) -> sends Start Machine (0x07)
        handler.handleControlPointResponse(data: Data([0x80, 0x00, 0x01]), peripheral: transport)
        #expect(handler.isControlRequested == true)
        #expect(handler.isMachineStarted == false)
        #expect(transport.writtenPayloads == [Data([0x00]), Data([0x07])])
        
        // Trainer acknowledges Start Machine (0x80, 0x07, 0x01) -> flushes pending 250W (0x05, 0xFA, 0x00)
        handler.handleControlPointResponse(data: Data([0x80, 0x07, 0x01]), peripheral: transport)
        #expect(handler.isMachineStarted == true)
        #expect(handler.pendingPower == nil)
        #expect(transport.writtenPayloads == [Data([0x00]), Data([0x07]), Data([0x05, 0xFA, 0x00])])
        
        // Subsequent commands go directly without re-handshaking
        handler.setTargetPower(300, peripheral: transport)
        #expect(transport.writtenPayloads.last == Data([0x05, 0x2C, 0x01]))
    }
    
    @Test func testFTMSResistanceHandshakeAndControlNotPermittedReacquisition() {
        let handler = FTMSHandler(retryDelay: .milliseconds(5))
        let transport = MockFTMSControlPointTransport()
        
        handler.setResistanceLevel(50.0, peripheral: transport)
        #expect(transport.writtenPayloads == [Data([0x00])])
        
        handler.handleControlPointResponse(data: Data([0x80, 0x00, 0x01]), peripheral: transport)
        handler.handleControlPointResponse(data: Data([0x80, 0x07, 0x01]), peripheral: transport)
        #expect(transport.writtenPayloads.last == Data([0x04, 0xF4, 0x01]))
        
        // Simulate Control Not Permitted (0x05) on Set Target Resistance (0x04)
        handler.handleControlPointResponse(data: Data([0x80, 0x04, 0x05]), peripheral: transport)
        #expect(handler.isControlRequested == false)
        #expect(handler.isMachineStarted == false)
        
        // Next command must re-request control
        transport.clearWrites()
        handler.setTargetPower(200, peripheral: transport)
        #expect(transport.writtenPayloads == [Data([0x00])])
        #expect(handler.pendingPower == 200)
    }
    
    @Test func testFTMSOperationFailedResetsAndRetriesUpToMaxLimit() async {
        let handler = FTMSHandler(retryDelay: .milliseconds(5))
        let transport = MockFTMSControlPointTransport()
        
        // 3 failures -> each sends Reset (0x01) and schedules Request Control (0x00) retry
        for attempt in 1...3 {
            transport.clearWrites()
            handler.handleControlPointResponse(data: Data([0x80, 0x00, 0x04]), peripheral: transport)
            #expect(handler.controlRetryCount == attempt)
            #expect(transport.writtenPayloads == [Data([0x01])])
            await handler.waitForRetry()
            #expect(transport.writtenPayloads == [Data([0x01]), Data([0x00])])
        }
        
        // 4th failure must NOT retry beyond maxControlRetries
        transport.clearWrites()
        handler.handleControlPointResponse(data: Data([0x80, 0x00, 0x04]), peripheral: transport)
        await handler.waitForRetry()
        #expect(handler.controlRetryCount == 3)
        #expect(transport.writtenPayloads.isEmpty)
    }
    
    @Test func testFTMSDropsCommandsWhenNoControlPointCharacteristic() {
        let handler = FTMSHandler()
        let transport = MockFTMSControlPointTransport()
        transport.hasControlPoint = false
        
        handler.setTargetPower(250, peripheral: transport)
        handler.setResistanceLevel(40.0, peripheral: transport)
        #expect(transport.writtenPayloads.isEmpty)
        #expect(handler.pendingPower == nil)
        #expect(handler.pendingResistance == nil)
    }
    
    // MARK: - BluetoothManager Driver Integration & Error Reporting
    
    @Test func testBluetoothManagerReportsPowerAndAuthStateErrorsAndDelegatesActions() {
        let settings = MockSettingsProvider()
        let errorManager = ErrorManager()
        let driver = MockBluetoothDriver(state: .unknown)
        let manager = BluetoothManager(settings: settings, errorManager: errorManager, driver: driver)
        
        // Transition to poweredOff reports error
        driver.simulateStateChange(.poweredOff)
        #expect(manager.state == .poweredOff)
        if case .bluetooth(.poweredOff) = errorManager.currentError {
            // expected
        } else {
            Issue.record("Expected bluetooth.poweredOff error")
        }
        
        // Transition to unauthorized reports error
        driver.simulateStateChange(.unauthorized)
        if case .bluetooth(.unauthorized) = errorManager.currentError {
            // expected
        } else {
            Issue.record("Expected bluetooth.unauthorized error")
        }
        
        // Driver error callback forwards to ErrorManager
        driver.simulateError(.unexpectedDisconnect("KICKR"))
        if case .bluetooth(.unexpectedDisconnect(let name)) = errorManager.currentError {
            #expect(name == "KICKR")
        } else {
            Issue.record("Expected unexpectedDisconnect error")
        }
        
        // Scanning and real vs simulated peripheral routing
        manager.startScanning()
        #expect(driver.startScanningCallCount == 1)
        #expect(manager.isScanning == true)
        
        manager.stopScanning()
        #expect(driver.stopScanningCallCount == 1)
        #expect(manager.isScanning == false)
        
        let realDevice = MockTrainer(name: "Real Trainer")
        driver.peripherals = [realDevice]
        driver.onUpdate?()
        manager.addSimulatedDevice(name: "Sim Bike")
        #expect(manager.peripherals.count == 2)
        
        manager.connect(peripheral: realDevice)
        manager.disconnect(peripheral: realDevice)
        #expect(driver.connectedPeripheralIDs == [realDevice.id])
        #expect(driver.disconnectedPeripheralIDs == [realDevice.id])
    }
    
    // MARK: - Additional SensorDataParser Flag Layouts
    
    @Test func testSensorDataParserAdditionalFlagCombinations() {
        // Empty / too-short payloads never crash
        #expect(SensorDataParser.parseHeartRate(data: Data()).hr == nil)
        #expect(SensorDataParser.parseCyclingPower(data: Data([0x00, 0x00]), lastCrankRevs: nil, lastCrankTime: nil).power == nil)
        #expect(SensorDataParser.parseIndoorBikeData(data: Data([0x00])).power == nil)
        #expect(SensorDataParser.parseCSC(data: Data(), lastCrankRevs: nil, lastCrankTime: nil).cadence == nil)
        
        // Heart Rate with 8-bit HR + Energy Expended (0x08) + RR Intervals (0x10)
        // Flags = 0x18, HR = 142 (0x8E), Energy = 2 bytes, RR = 1024 (1.0s)
        let hrEnergyRR = Data([0x18, 0x8E, 0x34, 0x12, 0x00, 0x04])
        let hrResult = SensorDataParser.parseHeartRate(data: hrEnergyRR)
        #expect(hrResult.hr == 142)
        #expect(hrResult.rrIntervals.count == 1)
        #expect(abs((hrResult.rrIntervals.first ?? 0) - 1.0) < 0.001)
        
        // Cycling Power with Pedal Power Balance (0x0001) + Accumulated Torque (0x0004) + Wheel Rev (0x0010) + Crank (0x0020)
        // Flags = 0x0035, Power = 220W (0x00DC), Balance = 102 (51.0%), Torque (2B), Wheel (6B), Crank Revs = 2, Time = 1024
        let fullCPS = Data([
            0x35, 0x00,
            0xDC, 0x00,
            102,
            0x00, 0x00,
            0x01, 0x02, 0x03, 0x04, 0x05, 0x06,
            0x02, 0x00, 0x00, 0x04
        ])
        let cpsResult = SensorDataParser.parseCyclingPower(data: fullCPS, lastCrankRevs: 1, lastCrankTime: 0)
        #expect(cpsResult.power == 220)
        #expect(cpsResult.balance == 51.0)
        #expect(cpsResult.cadence == 60)
        
        // CSC with Wheel Rev (0x01) + Crank Rev (0x02) -> Flags 0x03
        let cscWithWheel = Data([
            0x03,
            0x10, 0x00, 0x00, 0x00, 0x00, 0x04, // 6 bytes wheel data
            0x02, 0x00, 0x00, 0x04              // Crank revs = 2, time = 1024
        ])
        let cscResult = SensorDataParser.parseCSC(data: cscWithWheel, lastCrankRevs: 1, lastCrankTime: 0)
        #expect(cscResult.cadence == 60)
        
        // Indoor Bike Data with Speed (bit 0 = 0), Avg Speed (0x02), Inst Cad (0x04), Avg Cad (0x08),
        // Total Dist (0x10, 3B), Resistance (0x20), Inst Power (0x40) -> Flags = 0x007E
        let fullIBD = Data([
            0x7E, 0x00,
            0x00, 0x00,       // Inst Speed
            0x00, 0x00,       // Avg Speed
            0xAA, 0x00,       // Inst Cadence = 170 / 2 = 85 rpm
            0x00, 0x00,       // Avg Cadence
            0x01, 0x02, 0x03, // Total Distance (UInt24)
            0x28, 0x00,       // Resistance
            0x18, 0x01        // Inst Power = 280W
        ])
        let ibdResult = SensorDataParser.parseIndoorBikeData(data: fullIBD)
        #expect(ibdResult.cadence == 85)
        #expect(ibdResult.power == 280)
    }
    
    // MARK: - SimulatedPeripheral Deterministic Physics
    
    @Test func testSimulatedPeripheralDeterministicERGAndResistanceSteps() {
        let clock = TestClock()
        let settings = MockSettingsProvider()
        settings.userFTP = 250
        settings.maxHR = 190
        
        let sim = SimulatedPeripheral(name: "Det Sim", settings: settings, autoStart: false, deterministic: true, now: clock.now)
        
        // Disconnected zeroes power and cadence
        sim.isConnected = false
        sim.stepSimulation()
        #expect(sim.cyclingPower == 0)
        #expect(sim.cadence == 0)
        
        // Connect in ERG mode @ 250W
        sim.isConnected = true
        sim.setTargetPower(250)
        for _ in 0..<25 {
            clock.advance(by: 1.0)
            sim.stepSimulation()
        }
        #expect((sim.cyclingPower ?? 0) >= 245 && (sim.cyclingPower ?? 0) <= 255)
        #expect((sim.cadence ?? 0) >= 88 && (sim.cadence ?? 0) <= 92)
        #expect((sim.heartRate ?? 0) > 60)
        #expect(sim.powerBalance == 50.0)
        #expect(sim.latestRRIntervals.count == 1)
        
        // Switch to Resistance mode (80%)
        sim.setResistanceLevel(80.0)
        for _ in 0..<20 {
            clock.advance(by: 1.0)
            sim.stepSimulation()
        }
        #expect((sim.cyclingPower ?? 0) > 180)
    }
    
    // MARK: - BLE Diagnostics Logger
    
    @Test func testBLEDiagnosticsLoggerPersistsHexTrafficBoundsMemoryAndRotatesOldFiles() async throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("BLEDiagnosticsTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        
        // Seed 5 older session logs to verify rolling file retention (maxFiles = 3 -> keeps 2 oldest-surviving + 1 active)
        let baseDate = Date(timeIntervalSinceNow: -3600)
        for i in 1...5 {
            let oldURL = dir.appendingPathComponent("ble-2026-01-0\(i)_10-00-00-abcd.log")
            try "old log \(i)\n".write(to: oldURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes(
                [.creationDate: baseDate.addingTimeInterval(Double(i * 60)),
                 .modificationDate: baseDate.addingTimeInterval(Double(i * 60))],
                ofItemAtPath: oldURL.path
            )
        }
        
        let logger = BLEDiagnosticsLogger.createForTesting(
            directory: dir,
            maxInMemoryEntries: 5,
            maxFiles: 3,
            maxTotalBytes: 50 * 1024 * 1024
        )
        
        let vectorID = UUID()
        logger.log(.connection, device: "Vector 3", deviceID: vectorID, message: "didConnect state=connected")
        logger.log(
            .rx,
            device: "Vector 3",
            deviceID: vectorID,
            message: "char=2A63 pwr=210W bal=50.0%L",
            rawData: Data([0x25, 0x00, 0xD2, 0x00])
        )
        for i in 0..<8 {
            logger.log(.rx, device: "Vector 3", deviceID: vectorID, message: "sample=\(i)")
        }
        
        // In-memory ring buffer stays bounded while total count tracks all logged events
        #expect(logger.totalLoggedCount == 10)
        #expect(logger.recentEntries.count == 5)
        
        // Wait briefly for detached append tasks, then flush synchronously and inspect disk contents
        try await Task.sleep(for: .milliseconds(100))
        let activeURL = await logger.flushNow()
        let content = await logger.readLogText(url: activeURL)
        #expect(content.contains("# FitnessDeviceLab BLE Diagnostics Log"))
        #expect(content.contains("[CONN] Vector 3"))
        #expect(content.contains("hex=25 00 d2 00"))
        #expect(content.contains("sample=7"))
        
        // Rolling retention enforces maxFiles = 3 (active session + 2 newest previous files)
        let files = await logger.listLogFiles()
        #expect(files.count == 3)
        #expect(files.first?.isCurrentSession == true)
        
        // Deleting older logs preserves the active session file
        await logger.deleteOlderLogs()
        let remaining = await logger.listLogFiles()
        #expect(remaining.count == 1)
        #expect(remaining[0].isCurrentSession == true)
        
        // Formatting helpers
        #expect(BLEDiagnosticsLogger.hexString(from: Data([0x0A, 0xFF, 0x00])) == "0a ff 00")
        #expect(BLEDiagnosticsLogger.describeProperties([.read, .notify, .write]) == "read,write,notify")
        #expect(BLEDiagnosticsLogger.describeState(.poweredOn) == "poweredOn")
    }
}
