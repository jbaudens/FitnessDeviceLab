import Testing
import Foundation
import CoreLocation
import GoogleGenerativeAI
@testable import FitnessDeviceLab

private final class StubLLMProvider: LLMProvider, @unchecked Sendable {
    var queuedResponses: [AIChatMessage]
    private(set) var receivedHistories: [[AIChatMessage]] = []
    
    init(responses: [AIChatMessage]) {
        self.queuedResponses = responses
    }
    
    func sendMessage(history: [AIChatMessage], tools: [AITool]) async throws -> AIChatMessage {
        receivedHistories.append(history)
        if !queuedResponses.isEmpty {
            return queuedResponses.removeFirst()
        }
        return AIChatMessage(role: .assistant, content: "Done.")
    }
}

@MainActor
struct AIAssistantAndUITests {
    
    // MARK: - Retain Cycle Prevention
    
    @Test func testWorkoutEditorViewModelDoesNotLeakWithAssistantEnabled() {
        let settings = MockSettingsProvider()
        weak var weakVM: WorkoutEditorViewModel?
        weak var weakAssistant: WorkoutAssistantCoordinator?
        
        do {
            let vm = WorkoutEditorViewModel()
            vm.enableAssistant(settings: settings, apiKey: "test-key")
            weakVM = vm
            weakAssistant = vm.assistant
            #expect(weakVM != nil)
            #expect(weakAssistant != nil)
        }
        
        #expect(weakVM == nil, "WorkoutEditorViewModel should deallocate without retain cycle")
        #expect(weakAssistant == nil, "WorkoutAssistantCoordinator should deallocate with its ViewModel")
    }
    
    // MARK: - AI Tool Execution
    
    @Test func testUpdateStepsPreservesFlatPowerAndParsesLowercaseTypeAndConvertsHRToPower() async {
        let settings = MockSettingsProvider()
        settings.geminiApiKey = "test-api-key"
        
        let workout = StructuredWorkout(
            name: "Base",
            description: "Test",
            steps: [
                WorkoutStep(duration: 300, targetPowerPercent: 0.70, type: .work),
                WorkoutStep(duration: 300, targetHeartRatePercent: 0.80, type: .work)
            ]
        )
        let vm = WorkoutEditorViewModel(workout: workout)
        
        let toolCall1 = AIToolCall(
            id: "1",
            functionName: "update_steps",
            arguments: [
                "indices": AnyCodable([0, -1, 99]),
                "changes": AnyCodable([
                    "targetPowerPercent": 0.95,
                    "type": "recovery"
                ])
            ]
        )
        let toolCall2 = AIToolCall(
            id: "2",
            functionName: "update_steps",
            arguments: [
                "indices": AnyCodable([1]),
                "changes": AnyCodable([
                    "targetPowerPercent": 0.85
                ])
            ]
        )
        
        let provider = StubLLMProvider(responses: [
            AIChatMessage(role: .assistant, content: "", toolCalls: [toolCall1, toolCall2]),
            AIChatMessage(role: .assistant, content: "Updated both steps.")
        ])
        let coordinator = WorkoutAssistantCoordinator(viewModel: vm, settings: settings, provider: provider)
        
        await coordinator.sendUserMessage("Adjust steps")
        
        // Step 0: flat power updated without turning into a ramp, lowercase type parsed
        #expect(vm.steps[0].targetPowerPercent == 0.95)
        #expect(vm.steps[0].endTargetPowerPercent == 0.95)
        #expect(!vm.steps[0].isRamp)
        #expect(vm.steps[0].type == .recovery)
        
        // Step 1: HR converted to power with non-nil endTargetPowerPercent and cleared HR
        #expect(vm.steps[1].targetPowerPercent == 0.85)
        #expect(vm.steps[1].endTargetPowerPercent == 0.85)
        #expect(vm.steps[1].targetHeartRatePercent == nil)
        #expect(vm.steps[1].powerAt(time: 150) == 0.85)
    }
    
    @Test func testRemoveStepsDeduplicatesAndDuplicateBlockGuardsNegativeRepeats() async {
        let settings = MockSettingsProvider()
        settings.geminiApiKey = "test-api-key"
        
        let workout = StructuredWorkout(
            name: "Block Test",
            description: "",
            steps: [
                WorkoutStep(duration: 60, targetPowerPercent: 0.5, type: .warmup),
                WorkoutStep(duration: 60, targetPowerPercent: 0.9, type: .work),
                WorkoutStep(duration: 60, targetPowerPercent: 0.4, type: .cooldown)
            ]
        )
        let vm = WorkoutEditorViewModel(workout: workout)
        
        let removeCall = AIToolCall(
            id: "1",
            functionName: "remove_steps",
            arguments: ["indices": AnyCodable([1, 1, -1, 10])]
        )
        let dupCall = AIToolCall(
            id: "2",
            functionName: "duplicate_block",
            arguments: [
                "start": AnyCodable(0),
                "end": AnyCodable(0),
                "repeats": AnyCodable(-3)
            ]
        )
        
        let provider = StubLLMProvider(responses: [
            AIChatMessage(role: .assistant, content: "", toolCalls: [removeCall, dupCall]),
            AIChatMessage(role: .assistant, content: "Done.")
        ])
        let coordinator = WorkoutAssistantCoordinator(viewModel: vm, settings: settings, provider: provider)
        
        await coordinator.sendUserMessage("Remove step 1")
        
        #expect(vm.steps.count == 2)
        #expect(vm.steps[0].type == .warmup)
        #expect(vm.steps[1].type == .cooldown)
    }
    
    @Test func testMissingApiKeyUsesSettingsProviderAndShowsUpdatedMessage() async {
        let settings = MockSettingsProvider()
        settings.geminiApiKey = nil
        let vm = WorkoutEditorViewModel()
        let provider = StubLLMProvider(responses: [])
        let coordinator = WorkoutAssistantCoordinator(viewModel: vm, settings: settings, provider: provider)
        
        await coordinator.sendUserMessage("Make a workout")
        
        #expect(provider.receivedHistories.isEmpty)
        #expect(coordinator.errorMessage?.contains("Settings") == true)
    }
    
    @Test func testWorkoutToolRegistryUsesLTHRNotMaxHR() {
        let resetTool = WorkoutToolRegistry.tools.first(where: { $0.name == "reset_workout" })
        let props = resetTool?.parameters["properties"]?.value as? [String: Any]
        let stepsProp = props?["steps"] as? [String: Any]
        let itemSchema = stepsProp?["items"] as? [String: Any]
        let itemProps = itemSchema?["properties"] as? [String: Any]
        let hrProp = itemProps?["targetHeartRatePercent"] as? [String: Any]
        let desc = hrProp?["description"] as? String ?? ""
        
        #expect(desc.contains("LTHR"))
        #expect(!desc.contains("Max HR"))
        #expect(itemProps?["endTargetPowerPercent"] != nil)
    }
    
    // MARK: - GeminiAdapter History Grouping & JSONValue Boolean Bridging
    
    @Test func testGeminiAdapterGroupsMultiToolResponsesAndFollowUpIntoSingleUserTurn() {
        let adapter = GeminiAdapter(apiKey: "dummy")
        let call1 = AIToolCall(id: "c1", functionName: "add_steps", arguments: ["steps": AnyCodable([])])
        let call2 = AIToolCall(id: "c2", functionName: "set_metadata", arguments: ["name": AnyCodable("New")])
        
        let history: [AIChatMessage] = [
            AIChatMessage(role: .system, content: "System"),
            AIChatMessage(role: .user, content: "Do two things"),
            AIChatMessage(role: .assistant, content: "", toolCalls: [call1, call2]),
            AIChatMessage(role: .tool, content: "OK"),
            AIChatMessage(role: .tool, content: "OK"),
            AIChatMessage(role: .user, content: "Confirm briefly")
        ]
        
        let mapped = adapter.mapHistory(history)
        // Strict alternating: user -> model -> user (all tool responses + follow-up merged)
        #expect(mapped.count == 3)
        #expect(mapped[0].role == "user")
        #expect(mapped[1].role == "model")
        #expect(mapped[2].role == "user")
        #expect(mapped[2].parts.count == 3) // 2 function responses + 1 text follow-up
    }
    
    @Test func testJSONValueFromAnyDistinguishesCFBooleanFromNumbers() throws {
        let data = Data("{\"flag\":true,\"zero\":0,\"one\":1,\"ratio\":0.85}".utf8)
        let raw = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        
        let flagVal = JSONValue.fromAny(raw["flag"] as Any)
        let zeroVal = JSONValue.fromAny(raw["zero"] as Any)
        let oneVal = JSONValue.fromAny(raw["one"] as Any)
        let ratioVal = JSONValue.fromAny(raw["ratio"] as Any)
        
        #expect(flagVal == .bool(true))
        #expect(zeroVal == .number(0))
        #expect(oneVal == .number(1))
        #expect(ratioVal == .number(0.85))
        
        // Also verify native Swift primitives
        #expect(JSONValue.fromAny(true) == .bool(true))
        #expect(JSONValue.fromAny(false) == .bool(false))
        #expect(JSONValue.fromAny(0) == .number(0))
        #expect(JSONValue.fromAny(1) == .number(1))
        #expect(JSONValue.fromAny(0.85) == .number(0.85))
    }
    
    // MARK: - UI, Navigation, Location & Workout Model Fixes
    
    @Test func testErrorManagerKeepsStableIDUntilNewErrorReported() {
        let errorManager = ErrorManager()
        errorManager.report(.export(.noDataToExport))
        let firstID = errorManager.currentErrorID
        #expect(errorManager.currentErrorID == firstID)
        
        errorManager.report(.bluetooth(.poweredOff))
        #expect(errorManager.currentErrorID != firstID)
    }
    
    @Test func testLibrarySelectWorkoutDoesNotOverwriteActiveRecordingWorkout() {
        let storageKey = "com.fitnessdevicelab.tests.select.\(UUID().uuidString)"
        let defaults = UserDefaults.standard
        defer { defaults.removeObject(forKey: storageKey) }
        
        let repo = WorkoutRepository.createForTesting(storageKey: storageKey, userDefaults: defaults)
        let settings = SettingsManager()
        let timer = SessionTimer()
        let errorManager = ErrorManager()
        let manager = WorkoutSessionManager(
            settings: settings,
            locationProvider: MockLocationProvider(),
            sessionTimer: timer,
            recorderA: SessionRecorder(settings: settings),
            recorderB: SessionRecorder(settings: settings),
            errorManager: errorManager
        )
        let nav = NavigationManager()
        let vm = LibraryViewModel(repository: repo, workoutManager: manager, settings: settings, navigationManager: nav)
        
        let w1 = StructuredWorkout(name: "Active", description: "", steps: [WorkoutStep(duration: 600, targetPowerPercent: 0.7)])
        let w2 = StructuredWorkout(name: "Other", description: "", steps: [WorkoutStep(duration: 60, targetPowerPercent: 0.9)])
        
        manager.selectedWorkout = w1
        manager.startWorkout(recA: manager.recorderA, recB: manager.recorderB, control: nil)
        manager.startRecording()
        
        vm.selectWorkout(w2)
        #expect(manager.selectedWorkout?.id == w1.id)
        #expect(nav.selectedTab == .workout)
        manager.stopWorkout()
    }
    
    @Test func testWorkoutPlayerViewModelSharesRecordersWithSessionManager() {
        let settings = MockSettingsProvider()
        let errorManager = ErrorManager()
        let manager = WorkoutSessionManager(
            settings: settings,
            locationProvider: MockLocationProvider(),
            sessionTimer: SessionTimer(),
            recorderA: SessionRecorder(settings: settings),
            recorderB: SessionRecorder(settings: settings),
            errorManager: errorManager
        )
        let bluetooth = BluetoothManager(settings: settings, errorManager: errorManager)
        let vm = WorkoutPlayerViewModel(workoutManager: manager, bluetoothManager: bluetooth, settings: settings)
        
        #expect(vm.recorderA === manager.recorderA)
        #expect(vm.recorderB === manager.recorderB)
    }
    
    @Test func testGenericMetricGraphReturnsNilOnDropoutsAndConvertsSpeedToKmh() {
        let settings = MockSettingsProvider()
        let recorder = SessionRecorder(settings: settings)
        let dropoutPoint = Trackpoint(time: Date(), hr: nil, power: nil, cadence: nil, speed: nil)
        let validPoint = Trackpoint(time: Date(), hr: 150, power: 250, cadence: 90, speed: 10.0)
        
        let hrGraph = GenericMetricGraphView(field: .currentHR, recorder: recorder, chartPoints: [], userFTP: 250, userLTHR: 170)
        let pwrGraph = GenericMetricGraphView(field: .currentPower, recorder: recorder, chartPoints: [], userFTP: 250, userLTHR: 170)
        let speedGraph = GenericMetricGraphView(field: .speed, recorder: recorder, chartPoints: [], userFTP: 250, userLTHR: 170)
        
        #expect(hrGraph.valueForField(dropoutPoint) == nil)
        #expect(pwrGraph.valueForField(dropoutPoint) == nil)
        #expect(speedGraph.valueForField(dropoutPoint) == nil)
        #expect(hrGraph.valueForField(validPoint) == 150.0)
        #expect(pwrGraph.valueForField(validPoint) == 250.0)
        #expect(speedGraph.valueForField(validPoint) == 36.0)
    }
    
    @Test func testDefaultTest30MinWorkoutDurationIs30Minutes() {
        let workout = DefaultWorkouts.all.first(where: { $0.name == "Test: 30 Min Aerobic" })
        #expect(workout != nil)
        #expect(workout?.totalDuration == 1800)
    }
    
    @Test func testLocationManagerRespectsVerticalAccuracyForSeaLevelAndInvalidAltitude() {
        let locManager = LocationManager()
        let dummyCLManager = CLLocationManager()
        
        // Valid sea-level reading (verticalAccuracy >= 0)
        let seaLevel = CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: 0, longitude: 0),
            altitude: 0.0,
            horizontalAccuracy: 5.0,
            verticalAccuracy: 3.0,
            timestamp: Date()
        )
        locManager.locationManager(dummyCLManager, didUpdateLocations: [seaLevel])
        #expect(locManager.currentAltitude == 0.0)
        
        // Invalid altitude reading (verticalAccuracy < 0)
        let invalidAlt = CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: 0, longitude: 0),
            altitude: 1234.0,
            horizontalAccuracy: 5.0,
            verticalAccuracy: -1.0,
            timestamp: Date()
        )
        locManager.locationManager(dummyCLManager, didUpdateLocations: [invalidAlt])
        #expect(locManager.currentAltitude == nil)
    }
}
