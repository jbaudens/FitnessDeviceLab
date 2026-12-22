import Testing
import Foundation
@testable import FitnessDeviceLab

// MARK: - Test Doubles

private actor MockHTTPTransport: HTTPTransport {
    struct StubResponse: Sendable {
        let statusCode: Int
        let data: Data
    }
    
    private var responses: [StubResponse]
    private(set) var recordedRequests: [URLRequest] = []
    
    init(responses: [StubResponse]) {
        self.responses = responses
    }
    
    nonisolated func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        try await handle(request)
    }
    
    private func handle(_ request: URLRequest) throws -> (Data, URLResponse) {
        recordedRequests.append(request)
        let stub = responses.isEmpty ? StubResponse(statusCode: 200, data: Data()) : responses.removeFirst()
        let url = request.url ?? URL(fileURLWithPath: "/")
        let http = HTTPURLResponse(url: url, statusCode: stub.statusCode, httpVersion: nil, headerFields: nil)!
        return (stub.data, http)
    }
    
    func requests() -> [URLRequest] {
        recordedRequests
    }
}

private actor StubIntervalsClient: IntervalsICUClientProtocol {
    var profileToReturn = IntervalsAthleteProfile(id: "i12345", name: "Alex Rider")
    var plannedToReturn: [IntervalsPlannedWorkout] = []
    var downloadedZWOData: Data = Data()
    var uploadReceipt = IntervalsUploadReceipt(activityID: "a987654", athleteID: "i12345")
    var errorToThrow: Error? = nil
    private(set) var uploadedFileNames: [String] = []
    private(set) var downloadedEventIDs: [Int] = []
    
    nonisolated func testConnection(apiKey: String, athleteID: String) async throws -> IntervalsAthleteProfile {
        try await _testConnection()
    }
    
    private func _testConnection() throws -> IntervalsAthleteProfile {
        if let err = errorToThrow { throw err }
        return profileToReturn
    }
    
    nonisolated func fetchPlannedWorkouts(
        fromDayKey oldest: String,
        toDayKey newest: String,
        apiKey: String,
        athleteID: String
    ) async throws -> [IntervalsPlannedWorkout] {
        try await _fetchPlanned()
    }
    
    private func _fetchPlanned() throws -> [IntervalsPlannedWorkout] {
        if let err = errorToThrow { throw err }
        return plannedToReturn
    }
    
    nonisolated func downloadWorkoutData(eventID: Int, apiKey: String, athleteID: String) async throws -> Data {
        try await _download(eventID: eventID)
    }
    
    private func _download(eventID: Int) throws -> Data {
        if let err = errorToThrow { throw err }
        downloadedEventIDs.append(eventID)
        return downloadedZWOData
    }
    
    nonisolated func uploadActivity(
        fileURL: URL,
        name: String,
        description: String?,
        externalID: String?,
        apiKey: String,
        athleteID: String
    ) async throws -> IntervalsUploadReceipt {
        try await _upload(fileName: fileURL.lastPathComponent)
    }
    
    private func _upload(fileName: String) throws -> IntervalsUploadReceipt {
        if let err = errorToThrow { throw err }
        uploadedFileNames.append(fileName)
        return uploadReceipt
    }
    
    func recordedUploads() -> [String] { uploadedFileNames }
    func recordedDownloads() -> [Int] { downloadedEventIDs }
}

// MARK: - Suite

@Suite("Intervals.icu Integration & Calendar History")
@MainActor
struct IntervalsICUAndCalendarTests {
    
    private func makeUTCYearMonthCalendar() -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        cal.firstWeekday = 1 // Sunday
        return cal
    }
    
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("IntervalsTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    
    private static let sampleZWO = """
    <?xml version="1.0" encoding="UTF-8"?>
    <workout_file>
        <name>VO2 Intervals</name>
        <description>3x4m @ 112%</description>
        <workout>
            <Warmup Duration="600" PowerLow="0.50" PowerHigh="0.75"/>
            <IntervalsT Repeat="3" OnDuration="240" OffDuration="180" OnPower="1.12" OffPower="0.50" Cadence="95"/>
            <Cooldown Duration="300" PowerLow="0.60" PowerHigh="0.40"/>
        </workout>
    </workout_file>
    """
    
    // MARK: - Auth & Service API Tests
    
    @Test func authorizationHeaderEncodesBasicAPIKeyAndNormalizesAthleteID() {
        let header = IntervalsICUService.authorizationHeader(apiKey: "  secret123  ")
        let expected = "Basic " + Data("API_KEY:secret123".utf8).base64EncodedString()
        #expect(header == expected)
        #expect(IntervalsICUService.normalizedAthleteID("") == "0")
        #expect(IntervalsICUService.normalizedAthleteID("  i4242 ") == "i4242")
    }
    
    @Test func fetchPlannedWorkoutsDecodesEventsAndEmbeddedZWOAndHandles401() async throws {
        let zwoBase64 = Data(Self.sampleZWO.utf8).base64EncodedString()
        let json = """
        [
            {
                "id": 46696127,
                "start_date_local": "2026-12-22T07:30:00",
                "type": "Ride",
                "category": "WORKOUT",
                "name": "Threshold Booster",
                "description": "Hold 95 rpm",
                "moving_time": 2160,
                "icu_training_load": 68.5,
                "workout_filename": "Threshold_Booster.zwo",
                "workout_file_base64": "\(zwoBase64)"
            }
        ]
        """
        
        let transport = MockHTTPTransport(responses: [
            .init(statusCode: 200, data: Data(json.utf8)),
            .init(statusCode: 401, data: Data("Unauthorized".utf8))
        ])
        let service = IntervalsICUService(transport: transport)
        
        let workouts = try await service.fetchPlannedWorkouts(
            fromDayKey: "2026-12-01",
            toDayKey: "2026-12-31",
            apiKey: "my-key",
            athleteID: ""
        )
        
        #expect(workouts.count == 1)
        let first = try #require(workouts.first)
        #expect(first.id == 46696127)
        #expect(first.dayKey == "2026-12-22")
        #expect(first.name == "Threshold Booster")
        #expect(first.plannedTSS == 68.5)
        
        let structured = try #require(first.parsedStructuredWorkout(userFTP: 260))
        #expect(structured.name == "Threshold Booster")
        #expect(structured.steps.count == 8) // 1 warmup + 3*2 intervals + 1 cooldown
        
        let reqs = await transport.requests()
        let firstReq = try #require(reqs.first)
        #expect(firstReq.url?.path.contains("/api/v1/athlete/0/events") == true)
        #expect(firstReq.url?.query?.contains("category=WORKOUT") == true)
        #expect(firstReq.url?.query?.contains("ext=zwo") == true)
        #expect(firstReq.value(forHTTPHeaderField: "Authorization") == IntervalsICUService.authorizationHeader(apiKey: "my-key"))
        
        // Second response (401) throws .invalidCredentials
        await #expect(throws: IntervalsICUError.invalidCredentials) {
            _ = try await service.fetchPlannedWorkouts(
                fromDayKey: "2026-12-01",
                toDayKey: "2026-12-31",
                apiKey: "bad-key",
                athleteID: "0"
            )
        }
    }
    
    @Test func uploadActivityBuildsMultipartRequestAndParsesReceipt() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fitURL = dir.appendingPathComponent("Morning_Ride.fit")
        try Data([0x0E, 0x10, 0x2E, 0x46, 0x49, 0x54]).write(to: fitURL)
        
        let responseJSON = #"[{"id":"a555111","icu_athlete_id":"i999"}]"#
        let transport = MockHTTPTransport(responses: [
            .init(statusCode: 201, data: Data(responseJSON.utf8))
        ])
        let service = IntervalsICUService(transport: transport)
        
        let receipt = try await service.uploadActivity(
            fileURL: fitURL,
            name: "Morning Ride",
            description: "Indoor test",
            externalID: "ext-123",
            apiKey: "upload-key",
            athleteID: "i999"
        )
        
        #expect(receipt.activityID == "a555111")
        #expect(receipt.athleteID == "i999")
        
        let req = try #require(await transport.requests().first)
        #expect(req.httpMethod == "POST")
        #expect(req.url?.path.contains("/api/v1/athlete/i999/activities") == true)
        #expect(req.url?.query?.contains("external_id=ext-123") == true)
        #expect(req.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data; boundary=") == true)
        let bodyString = String(data: req.httpBody ?? Data(), encoding: .isoLatin1) ?? ""
        #expect(bodyString.contains("name=\"file\"; filename=\"Morning_Ride.fit\""))
    }
    
    // MARK: - Settings & Keychain Persistence
    
    @Test func settingsManagerPersistsIntervalsKeyInSecretStoreAndTestsConnection() async throws {
        let (defaults, suiteName) = makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let secretStore = InMemorySecretStore()
        
        let settings = SettingsManager(defaults: defaults, secretStore: secretStore)
        #expect(settings.isIntervalsConfigured == false)
        
        settings.setIntervalsApiKey("icu_secret_key")
        settings.setIntervalsAthleteID("i777")
        #expect(settings.isIntervalsConfigured == true)
        
        // Reload from persisted defaults + secret store
        let reloaded = SettingsManager(defaults: defaults, secretStore: secretStore)
        #expect(reloaded.intervalsApiKey == "icu_secret_key")
        #expect(reloaded.intervalsAthleteID == "i777")
        
        let stubClient = StubIntervalsClient()
        let vm = SettingsViewModel(settings: reloaded, intervalsClient: stubClient)
        await vm.testIntervalsConnection()
        #expect(vm.intervalsConnectionStatus == .connected(athleteName: "Alex Rider"))
        
        vm.resetToDefaults()
        #expect(reloaded.intervalsApiKey == nil)
        #expect(reloaded.intervalsAthleteID == "0")
        #expect(vm.intervalsConnectionStatus == .idle)
    }
    
    // MARK: - PlannedWorkoutStore Cache
    
    @Test func plannedWorkoutStorePersistsAndMergesDateRanges() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("planned.json")
        let cal = makeUTCYearMonthCalendar()
        
        let novDate = IntervalsICUService.parseLocalStartDate("2026-11-15T08:00:00", calendar: cal)!.date
        let decDate1 = IntervalsICUService.parseLocalStartDate("2026-12-10T08:00:00", calendar: cal)!.date
        let decDate2 = IntervalsICUService.parseLocalStartDate("2026-12-22T08:00:00", calendar: cal)!.date
        
        let novWorkout = IntervalsPlannedWorkout(id: 1, dayKey: "2026-11-15", startDateLocal: novDate, name: "Nov Ride", description: "")
        let decOld = IntervalsPlannedWorkout(id: 2, dayKey: "2026-12-10", startDateLocal: decDate1, name: "Old Dec Ride", description: "")
        let decNew = IntervalsPlannedWorkout(id: 3, dayKey: "2026-12-22", startDateLocal: decDate2, name: "New Dec Ride", description: "")
        
        let store = PlannedWorkoutStore(fileURL: fileURL)
        store.replaceWorkouts([novWorkout, decOld], inDayRange: "2026-11-01", to: "2026-12-31")
        #expect(store.plannedWorkouts.count == 2)
        
        // Syncing December replaces Dec 1..31 (removing decOld, adding decNew) while preserving November
        store.replaceWorkouts([decNew], inDayRange: "2026-12-01", to: "2026-12-31")
        #expect(store.plannedWorkouts.map(\.id) == [1, 3])
        
        // Reload from disk confirms atomic persistence
        let reloaded = PlannedWorkoutStore(fileURL: fileURL)
        #expect(reloaded.plannedWorkouts.map(\.id) == [1, 3])
    }
    
    // MARK: - Calendar HistoryViewModel & Upload Flows
    
    @Test func historyViewModelCalendarGridSyncLoadSaveAndUploadWorkEndToEnd() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let cal = makeUTCYearMonthCalendar()
        let dec22 = IntervalsICUService.parseLocalStartDate("2026-12-22T12:00:00", calendar: cal)!.date
        let dec20 = IntervalsICUService.parseLocalStartDate("2026-12-20T09:00:00", calendar: cal)!.date
        
        let fitFile = dir.appendingPathComponent("Tempo_2026-12-20.fit")
        try Data([0x0E, 0x10]).write(to: fitFile)
        
        let historyStore = SessionHistoryStore(directory: dir.appendingPathComponent("History", isDirectory: true))
        var metrics = AggregatedMetrics()
        metrics.standard.avgPower = 210
        metrics.standard.normalizedPower = 220
        metrics.standard.tss = 65
        let recorded = historyStore.recordSession(
            workoutName: "Tempo Ride",
            startTime: dec20,
            durationSeconds: 3600,
            primaryMetrics: metrics,
            trackpointsA: [Trackpoint(time: dec20, power: 210)],
            trackpointsB: [],
            setADeviceNames: "Trainer",
            setBDeviceNames: nil,
            exportedFiles: [fitFile]
        )
        
        let plannedStore = PlannedWorkoutStore(fileURL: dir.appendingPathComponent("planned.json"))
        let stubClient = StubIntervalsClient()
        let plannedWithoutInlineZWO = IntervalsPlannedWorkout(
            id: 777,
            dayKey: "2026-12-22",
            startDateLocal: dec22,
            name: "Coach VO2",
            description: "Hard intervals",
            movingTimeSeconds: 2160,
            plannedTSS: 72,
            workoutFileName: "Coach_VO2.zwo",
            rawZWOData: nil // Forces lazy download fallback test!
        )
        await stubClient.setFixtures(planned: [plannedWithoutInlineZWO], downloadedZWO: Data(Self.sampleZWO.utf8))
        
        let settings = MockSettingsProvider()
        settings.intervalsApiKey = "test-key"
        settings.intervalsAthleteID = "0"
        
        let (defaults, suiteName) = makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let workoutRepo = WorkoutRepository.createForTesting(storageKey: "workouts", userDefaults: defaults)
        var loadedWorkout: StructuredWorkout? = nil
        
        let vm = HistoryViewModel(
            historyStore: historyStore,
            settings: settings,
            plannedStore: plannedStore,
            intervalsClient: stubClient,
            workoutRepository: workoutRepo,
            onLoadPlannedWorkout: { loadedWorkout = $0 },
            calendar: cal,
            now: { dec22 }
        )
        
        // Sync displayed month (Dec 2026)
        await vm.syncDisplayedMonth()
        #expect(vm.selectedDayKey == "2026-12-22")
        #expect(vm.selectedDayPlannedWorkouts.count == 1)
        #expect(vm.sessions(forDayKey: "2026-12-20").count == 1)
        
        let rollup = vm.monthRollup
        #expect(rollup.completedCount == 1)
        #expect(rollup.completedTSS == 65)
        #expect(rollup.plannedCount == 1)
        #expect(vm.calendarWeeks.allSatisfy { $0.days.count == 7 })
        
        // Load into player lazily downloads .zwo, caches it, and hands StructuredWorkout to callback
        await vm.loadPlannedWorkoutIntoPlayer(plannedWithoutInlineZWO)
        #expect(loadedWorkout?.name == "Coach VO2")
        #expect(loadedWorkout?.steps.count == 8)
        #expect(await stubClient.recordedDownloads() == [777])
        
        // Save to library uses cached .zwo (no second download) and persists into repository
        let countBefore = workoutRepo.allWorkouts.count
        await vm.savePlannedWorkoutToLibrary(vm.selectedDayPlannedWorkouts[0])
        #expect(workoutRepo.allWorkouts.count == countBefore + 1)
        #expect(vm.savedPlannedIDs.contains(777))
        #expect(await stubClient.recordedDownloads() == [777])
        
        // Upload completed session .FIT to Intervals.icu
        await vm.uploadSessionToIntervals(recorded)
        #expect(vm.uploadedSessionIDs.contains(recorded.id))
        #expect(await stubClient.recordedUploads() == ["Tempo_2026-12-20.fit"])
        
        // Month navigation & jumpToToday
        vm.nextMonth()
        #expect(vm.monthTitle.contains("2027"))
        vm.jumpToToday()
        #expect(vm.selectedDayKey == "2026-12-22")
    }
    
    @Test func workoutPlayerViewModelUploadsSummarySessionToIntervals() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fitFile = dir.appendingPathComponent("Summary_Ride.fit")
        try Data([0x0E, 0x10]).write(to: fitFile)
        
        let settings = MockSettingsProvider()
        settings.intervalsApiKey = "summary-key"
        let errorManager = ErrorManager()
        let manager = WorkoutSessionManager(
            settings: settings,
            locationProvider: MockLocationProvider(),
            sessionTimer: SessionTimer(autoStartSystemTimer: false),
            recorderA: SessionRecorder(settings: settings),
            recorderB: SessionRecorder(settings: settings),
            errorManager: errorManager
        )
        manager.exportedFiles = [fitFile]
        let bluetooth = BluetoothManager(settings: settings, errorManager: errorManager, driver: MockBluetoothDriver())
        let stubClient = StubIntervalsClient()
        
        let playerVM = WorkoutPlayerViewModel(
            workoutManager: manager,
            bluetoothManager: bluetooth,
            settings: settings,
            intervalsClient: stubClient
        )
        
        #expect(playerVM.isIntervalsConfigured == true)
        await playerVM.uploadCurrentSessionToIntervals()
        #expect(playerVM.intervalsUploadResult == .uploaded(activityID: "a987654"))
        #expect(await stubClient.recordedUploads() == ["Summary_Ride.fit"])
    }
}

private extension StubIntervalsClient {
    func setFixtures(planned: [IntervalsPlannedWorkout], downloadedZWO: Data) {
        self.plannedToReturn = planned
        self.downloadedZWOData = downloadedZWO
    }
}
