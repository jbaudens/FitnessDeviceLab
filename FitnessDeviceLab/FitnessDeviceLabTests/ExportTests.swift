import Testing
import Foundation
import FITSwiftSDK
@testable import FitnessDeviceLab

/// Minimal `XMLParserDelegate` that validates well-formedness and captures key TCX elements.
private final class TCXValidationParser: NSObject, XMLParserDelegate {
    private(set) var lapCount = 0
    private(set) var trackpointCount = 0
    private(set) var intensities: [String] = []
    private(set) var lapDistances: [Double] = []
    private(set) var parseError: Error?
    
    private var currentElement = ""
    private var elementStack: [String] = []
    private var buffer = ""
    
    func parse(xml: String) -> Bool {
        guard let data = xml.data(using: .utf8) else { return false }
        let parser = XMLParser(data: data)
        parser.delegate = self
        let ok = parser.parse()
        if !ok {
            parseError = parser.parserError
        }
        return ok
    }
    
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        elementStack.append(elementName)
        currentElement = elementName
        buffer = ""
        if elementName == "Lap" {
            lapCount += 1
        } else if elementName == "Trackpoint" {
            trackpointCount += 1
        }
    }
    
    func parser(_ parser: XMLParser, foundCharacters string: String) {
        buffer += string
    }
    
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let trimmed = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if elementName == "Intensity" {
            intensities.append(trimmed)
        } else if elementName == "DistanceMeters", elementStack.dropLast().last == "Lap", let val = Double(trimmed) {
            lapDistances.append(val)
        }
        if !elementStack.isEmpty {
            elementStack.removeLast()
        }
        buffer = ""
    }
}

@Suite("Export")
struct ExportTests {
    
    let userWeight = 70.0
    
    private func createTrackpoints(startTime: Date = Date(timeIntervalSince1970: 1_710_792_000), count: Int = 60) -> [Trackpoint] {
        (0..<count).map { i in
            Trackpoint(
                time: startTime.addingTimeInterval(Double(i)),
                hr: 140 + (i % 5),
                power: 200 + (i % 10),
                cadence: 90,
                altitude: 100.0 + Double(i) * 0.1,
                powerBalance: 48.0 // 48% Left -> 52% Right in FIT
            )
        }
    }
    
    @Test func tcxExportProducesWellFormedXMLWithLapsAndDistances() throws {
        let tempDir = try makeTempExportDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        
        let start = Date(timeIntervalSince1970: 1_710_792_000)
        let trackpoints = createTrackpoints(startTime: start, count: 60)
        
        var lap1 = Lap(index: 0, startTime: start, type: .work)
        lap1.endTime = start.addingTimeInterval(30)
        lap1.activeDuration = 30
        var lap2 = Lap(index: 1, startTime: start.addingTimeInterval(30), type: .recovery)
        lap2.endTime = start.addingTimeInterval(60)
        lap2.activeDuration = 30
        
        let exporter = TCXExporter()
        let metadata = ExportMetadata(workoutName: "Test Workout")
        let url = try exporter.encode(metadata: metadata, trackpoints: trackpoints, userWeight: userWeight, laps: [lap1, lap2], outputDirectory: tempDir)
        
        #expect(url.lastPathComponent.contains("Test_Workout"))
        #expect(FileManager.default.fileExists(atPath: url.path))
        
        let content = try String(contentsOf: url, encoding: .utf8)
        let validator = TCXValidationParser()
        #expect(validator.parse(xml: content) == true, "TCX XML should parse cleanly: \(String(describing: validator.parseError))")
        #expect(validator.lapCount == 2)
        #expect(validator.trackpointCount == 60)
        #expect(validator.intensities == ["Active", "Resting"])
        #expect(validator.lapDistances.count == 2)
        #expect(validator.lapDistances.allSatisfy { $0 > 0 })
        
        #expect(content.contains("<ns3:Speed>"))
        #expect(content.contains("<ns3:Watts>"))
    }
    
    @Test func tcxExportThrowsOnEmptyTrackpoints() {
        let exporter = TCXExporter()
        #expect(throws: AppError.self) {
            _ = try exporter.encodeXML(metadata: ExportMetadata(workoutName: "Empty"), trackpoints: [], userWeight: userWeight)
        }
    }
    
    @Test @MainActor func fitExportRoundTripDecodesRecordsLapsDevicesAndBalance() throws {
        let start = Date(timeIntervalSince1970: 1_710_792_000)
        let trackpoints = createTrackpoints(startTime: start, count: 40)
        
        var lap1 = Lap(index: 0, startTime: start, type: .warmup)
        lap1.endTime = start.addingTimeInterval(20)
        lap1.activeDuration = 20
        var lap2 = Lap(index: 1, startTime: start.addingTimeInterval(20), type: .work)
        lap2.endTime = start.addingTimeInterval(40)
        lap2.activeDuration = 20
        
        let hrPeripheral = MockTrainer(name: "Garmin HRM")
        hrPeripheral.capabilities = [.heartRate]
        hrPeripheral.manufacturerName = "Garmin"
        hrPeripheral.modelNumber = "HRM-Pro"
        
        let powerPeripheral = MockTrainer(name: "Stages SB20")
        powerPeripheral.capabilities = [.cyclingPower, .fitnessMachine]
        powerPeripheral.manufacturerName = "Stages Cycling"
        powerPeripheral.modelNumber = "SB20"
        
        let encoder = FitEncoder()
        let data = try encoder.encode(
            trackpoints: trackpoints,
            laps: [lap1, lap2],
            hrSource: HeartRateSensor(peripheral: hrPeripheral),
            powerSource: PowerSensor(peripheral: powerPeripheral),
            userFTP: 250,
            userWeight: userWeight
        )
        
        // Round-trip decode via official Garmin FITSwiftSDK Decoder
        let stream = FITSwiftSDK.InputStream(data: data)
        let decoder = FITSwiftSDK.Decoder(stream: stream)
        #expect(try decoder.isFIT() == true)
        #expect(try decoder.checkIntegrity() == true)
        
        let listener = FitListener()
        decoder.addMesgListener(listener)
        try decoder.read()
        
        let messages = listener.fitMessages
        #expect(messages.fileIdMesgs.count == 1)
        #expect(messages.recordMesgs.count == 40)
        #expect(messages.lapMesgs.count == 2)
        #expect(messages.sessionMesgs.count == 1)
        #expect(messages.activityMesgs.count == 1)
        #expect(messages.deviceInfoMesgs.count == 2)
        
        // Verify sensor manufacturer mapping
        let manufacturers = messages.deviceInfoMesgs.compactMap { $0.getManufacturer() }
        #expect(manufacturers.contains(.garmin))
        #expect(manufacturers.contains(.stagesCycling))
        
        // Verify record telemetry & L/R balance (48% L -> 52% R with Right bit 0x80)
        let firstRecord = messages.recordMesgs.first
        #expect(firstRecord?.getHeartRate() == 140)
        #expect(firstRecord?.getPower() == 200)
        #expect(firstRecord?.getCadence() == 90)
        #expect(firstRecord?.getLeftRightBalance() == LeftRightBalance(52 | 0x80))
        
        // Verify laps & intensities
        #expect(messages.lapMesgs[0].getIntensity() == .warmup)
        #expect(messages.lapMesgs[1].getIntensity() == .active)
        #expect((messages.lapMesgs[0].getTotalDistance() ?? 0) > 0)
        #expect((messages.lapMesgs[1].getTotalDistance() ?? 0) > 0)
        #expect(messages.lapMesgs[0].getLeftRightBalance() == LeftRightBalance100(5200 | 0x8000))
        
        // Verify session summary
        let session = messages.sessionMesgs.first
        #expect(session?.getNumLaps() == 2)
        #expect(session?.getThresholdPower() == 250)
        #expect((session?.getTotalDistance() ?? 0) > 0)
        #expect(session?.getAvgPower() != nil)
        #expect(session?.getLeftRightBalance() == LeftRightBalance100(5200 | 0x8000))
    }
    
    @Test func fitExportThrowsOnEmptyTrackpoints() {
        let encoder = FitEncoder()
        #expect(throws: AppError.self) {
            _ = try encoder.encode(trackpoints: [], laps: [], hrSource: nil, powerSource: nil, userFTP: 250, userWeight: userWeight)
        }
    }
    
    @Test @MainActor func sessionRecorderStopExportsToIsolatedDirectory() throws {
        let tempDir = try makeTempExportDirectory()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        
        let settings = MockSettingsProvider()
        let recorder = SessionRecorder(settings: settings, exportDirectory: tempDir)
        let startTime = Date(timeIntervalSince1970: 1_710_792_000)
        
        let mockTrainer = MockTrainer()
        mockTrainer.capabilities.insert(.heartRate)
        mockTrainer.heartRate = 140
        
        recorder.hrSource = HeartRateSensor(peripheral: mockTrainer)
        recorder.isRecording = true
        
        for i in 0..<10 {
            recorder.pulse(time: startTime.addingTimeInterval(Double(i)), altitude: 100, rrIntervals: [], lapStartTime: startTime)
        }
        
        let metadata = ExportMetadata(workoutName: "Recorder Test")
        let files = try recorder.stop(metadata: metadata)
        
        #expect(files.count == 2) // TCX + FIT
        for file in files {
            #expect(file.deletingLastPathComponent().standardizedFileURL == tempDir.standardizedFileURL)
            #expect(FileManager.default.fileExists(atPath: file.path))
        }
    }
}

@Suite("FileNameGenerator")
struct FileNameGeneratorTests {
    @Test func testFileNameGeneration() {
        let startTime = Date(timeIntervalSince1970: 1710792000) // 2024-03-18 20:00:00 UTC
        
        // 1. Full Metadata
        let meta1 = ExportMetadata(workoutName: "Threshold Intervals", powerMeterName: "Quarq", hrmName: "HRM-Dual")
        let name1 = FileNameGenerator.generate(metadata: meta1, startTime: startTime, extension: "fit")
        #expect(name1 == "Threshold_Intervals_Quarq_HRM-Dual_2024-03-18T20-00-00.fit")
        
        // 2. Minimal Metadata
        let meta2 = ExportMetadata(workoutName: "FreeRide")
        let name2 = FileNameGenerator.generate(metadata: meta2, startTime: startTime, extension: "tcx")
        #expect(name2 == "FreeRide_2024-03-18T20-00-00.tcx")
        
        // 3. Metadata with spaces
        let meta3 = ExportMetadata(workoutName: "Long Ride", powerMeterName: "Stages Power", hrmName: nil)
        let name3 = FileNameGenerator.generate(metadata: meta3, startTime: startTime, extension: "fit")
        #expect(name3 == "Long_Ride_Stages_Power_2024-03-18T20-00-00.fit")
        
        // 4. Metadata with slashes
        let meta4 = ExportMetadata(workoutName: "VT1/VT2 Ramp")
        let name4 = FileNameGenerator.generate(metadata: meta4, startTime: startTime, extension: "fit")
        #expect(name4 == "VT1-VT2_Ramp_2024-03-18T20-00-00.fit")
    }
}
