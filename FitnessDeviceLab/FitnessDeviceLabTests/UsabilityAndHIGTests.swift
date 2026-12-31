import Testing
import Foundation
@testable import FitnessDeviceLab

private final class StubUsabilityLLMProvider: LLMProvider, @unchecked Sendable {
    var queuedResponses: [AIChatMessage]
    
    init(responses: [AIChatMessage]) {
        self.queuedResponses = responses
    }
    
    func sendMessage(history: [AIChatMessage], tools: [AITool]) async throws -> AIChatMessage {
        if !queuedResponses.isEmpty {
            return queuedResponses.removeFirst()
        }
        return AIChatMessage(role: .assistant, content: "Done.")
    }
}

@Suite("UsabilityAndHIG")
@MainActor
struct UsabilityAndHIGTests {
    
    // MARK: - Default Cycling Profile Glanceability
    
    @Test func defaultCyclingProfileShowsLivePowerAltitudePowerAndHeartRateOnPageOne() throws {
        let profile = ActivityProfile.defaultProfile
        #expect(profile.pinnedMetrics.contains(.power3s))
        #expect(profile.pinnedMetrics.contains(.currentHR))
        #expect(profile.pinnedMetrics.contains(.speed))
        #expect(profile.rideAnalyticsFields.contains(.avgPower))
        #expect(profile.rideAnalyticsFields.contains(.normalizedPower))
        #expect(profile.rideAnalyticsFields.contains(.rideAvgPowerDelta))
        #expect(profile.lapAnalyticsFields.contains(.lapAvgPower))
        #expect(profile.lapAnalyticsFields.contains(.lapAvgHR))
        #expect(profile.lapAnalyticsFields.contains(.lapAvgPowerDelta))
        
        #expect(profile.pages.count >= 2)
        #expect(profile.pages[0].title == "Pacing & Altitude")
        
        let primaryFields = profile.pages[0].fields
        #expect(primaryFields.contains(.power3s))
        #expect(primaryFields.contains(.slPower3s))
        #expect(primaryFields.contains(.currentHR))
        #expect(primaryFields.contains(.cadence))
        #expect(primaryFields.contains(.lapAvgPower))
        #expect(primaryFields.contains(.lapSlAvgPower))
        
        // Verify DataPage Codable backwards compatibility when "title" is absent
        let legacyJSON = Data("{\"id\":\"11111111-1111-1111-1111-111111111111\",\"fields\":[\"3s Power\",\"Heart Rate\"]}".utf8)
        let decoded = try JSONDecoder().decode(DataPage.self, from: legacyJSON)
        #expect(decoded.title == "")
        #expect(decoded.fields == [.power3s, .currentHR])
        
        // Verify ActivityProfile Codable backwards compatibility when pinned/ride/lap keys are absent
        let legacyProfileJSON = Data("""
        {
            "id": "22222222-2222-2222-2222-222222222222",
            "name": "Legacy Profile",
            "iconName": "bicycle",
            "colorName": "blue",
            "pages": [],
            "graphs": [{"workout": {}}]
        }
        """.utf8)
        let decodedProfile = try JSONDecoder().decode(ActivityProfile.self, from: legacyProfileJSON)
        #expect(decodedProfile.pinnedMetrics == ActivityProfile.defaultPinnedMetrics)
        #expect(decodedProfile.rideAnalyticsFields == ActivityProfile.defaultRideAnalyticsFields)
        #expect(decodedProfile.lapAnalyticsFields == ActivityProfile.defaultLapAnalyticsFields)
    }
    
    @Test func derivedDualSetDeltaFieldsRespectSharedSensorsAndComputeAverages() {
        let settings = MockSettingsProvider()
        let recA = SessionRecorder(settings: settings)
        let recB = SessionRecorder(settings: settings)
        
        let trainerA = MockTrainer(name: "Trainer A")
        trainerA.capabilities = [.cyclingPower, .heartRate, .cadence]
        recA.powerSource = PowerSensor(peripheral: trainerA)
        recA.hrSource = HeartRateSensor(peripheral: trainerA)
        recA.cadenceSource = CadenceSensor(peripheral: trainerA)
        
        // Single-set ride: derived deltas must stay hidden
        #expect(DataFieldType.rideAvgPowerDelta.isAvailable(recorderA: recA, recorderB: recB) == false)
        #expect(DataFieldType.rideAvgHRDelta.isAvailable(recorderA: recA, recorderB: recB) == false)
        #expect(DataFieldType.lapAvgPowerDelta.isAvailable(recorderA: recA, recorderB: recB) == false)
        #expect(DataFieldType.avgPower.isAvailable(recorderA: recA, recorderB: recB) == true)
        
        // Connect Set B with Power + HR (no Cadence)
        let trainerB = MockTrainer(name: "Pedals B")
        trainerB.capabilities = [.cyclingPower, .heartRate]
        recB.powerSource = PowerSensor(peripheral: trainerB)
        recB.hrSource = HeartRateSensor(peripheral: trainerB)
        
        #expect(DataFieldType.rideAvgPowerDelta.isAvailable(recorderA: recA, recorderB: recB) == true)
        #expect(DataFieldType.lapNPDelta.isAvailable(recorderA: recA, recorderB: recB) == true)
        #expect(DataFieldType.rideAvgHRDelta.isAvailable(recorderA: recA, recorderB: recB) == true)
        #expect(DataFieldType.rideAvgCadenceDelta.isAvailable(recorderA: recA, recorderB: recB) == false)
        
        // Populate ride & lap averages directly on engines and verify formatted deltas
        recA.engine.calculatedMetrics.standard.avgPower = 260
        recB.engine.calculatedMetrics.standard.avgPower = 250
        recA.engine.currentLapMetrics.hr.avg = 154
        recB.engine.currentLapMetrics.hr.avg = 152
        
        let ridePowerDelta = DataFieldType.rideAvgPowerDelta.dualDeltaDisplay(
            recorderA: recA,
            recorderB: recB,
            settings: settings
        )
        #expect(ridePowerDelta?.value == "+10W (+4.0%)")
        #expect(ridePowerDelta?.unit == "")
        
        let lapHRDelta = DataFieldType.lapAvgHRDelta.dualDeltaDisplay(
            recorderA: recA,
            recorderB: recB,
            settings: settings
        )
        #expect(lapHRDelta?.value == "+2")
        #expect(lapHRDelta?.unit == "bpm")
        
        // Verify lap HR and cadence badge helpers
        let hrBadge = SensorComparisonCalculator.lapHRDeltaBadge(avgHRA: 155, avgHRB: 150)
        #expect(hrBadge?.text == "HR +5")
        #expect(hrBadge?.severity == .caution)
        
        let cadBadge = SensorComparisonCalculator.lapCadenceDeltaBadge(avgCadA: 90, avgCadB: 91)
        #expect(cadBadge?.text == "CAD -1")
        #expect(cadBadge?.severity == .good)
    }
    
    // MARK: - Altitude Reference & Coach Context
    
    @Test func altitudeReferenceMapsFieldsAndComputesCoachSummary() {
        // Unified 3-way switcher: standard power fields adapt to Current / Home / Sea Level
        #expect(DataFieldType.power3s.resolved(for: .current) == .power3s)
        #expect(DataFieldType.power3s.resolved(for: .home) == .homePower3s)
        #expect(DataFieldType.power3s.resolved(for: .seaLevel) == .slPower3s)
        #expect(DataFieldType.normalizedPower.resolved(for: .home) == .homeNP)
        #expect(DataFieldType.normalizedPower.resolved(for: .seaLevel) == .slNP)
        #expect(DataFieldType.lapAvgPower.resolved(for: .current) == .lapAvgPower)
        #expect(DataFieldType.lapAvgPower.resolved(for: .home) == .lapHomeAvgPower)
        #expect(DataFieldType.lapAvgPower.resolved(for: .seaLevel) == .lapSlAvgPower)
        #expect(DataFieldType.lapNP.resolved(for: .seaLevel) == .lapSlNP)
        #expect(DataFieldType.currentHR.resolved(for: .home) == .currentHR)
        
        // Explicit Sea Level / Home fields stay fixed for side-by-side comparison if manually added
        #expect(DataFieldType.slPower3s.resolved(for: .current) == .slPower3s)
        #expect(DataFieldType.slPower3s.resolved(for: .home) == .slPower3s)
        #expect(DataFieldType.homePower3s.resolved(for: .seaLevel) == .homePower3s)
        
        // Current reference at home altitude notes "At Home Alt." and disables adjustment subtitle
        let atHomeCurrent = AltitudeContextSummary.compute(
            currentAltitude: 1600,
            ftpAltitude: 1600,
            userFTP: 250,
            reference: .current,
            unitSystem: .metric
        )
        #expect(atHomeCurrent.referenceFTPLabel == "Local FTP")
        #expect(atHomeCurrent.localFTP == 250)
        #expect(atHomeCurrent.referenceFTP == 250)
        #expect(atHomeCurrent.ftpSummaryText.contains("At Home Alt."))
        #expect(AltitudeContextSummary.hasMeaningfulPowerAdjustment(
            currentAltitude: 2500,
            ftpAltitude: 1600,
            reference: .current
        ) == false)
        #expect(AltitudeContextSummary.actualPowerSubtitle(
            actualPower: 200,
            currentAltitude: 2500,
            ftpAltitude: 1600,
            reference: .current
        ) == nil)
        
        let seaLevelSummary = AltitudeContextSummary.compute(
            currentAltitude: 0,
            ftpAltitude: 0,
            userFTP: 250,
            reference: .seaLevel,
            unitSystem: .metric
        )
        #expect(seaLevelSummary.isAtAltitude == false)
        #expect(seaLevelSummary.capacityBadgeText == "Sea Level")
        #expect(seaLevelSummary.localFTP == 250)
        #expect(seaLevelSummary.referenceFTP == 250)
        
        // Training at 1600m when FTP (250W) was tested at sea level (0m)
        let altitudeSummary = AltitudeContextSummary.compute(
            currentAltitude: 1600,
            ftpAltitude: 0,
            userFTP: 250,
            reference: .seaLevel,
            unitSystem: .imperial
        )
        #expect(altitudeSummary.isAtAltitude == true)
        #expect(altitudeSummary.elevationText.hasSuffix("ft"))
        #expect(altitudeSummary.localFTP < 250)
        #expect(altitudeSummary.referenceFTP == 250)
        #expect(altitudeSummary.referenceFTPLabel == "SL FTP")
        
        // Home reference uses user's home FTP label
        let homeSummary = AltitudeContextSummary.compute(
            currentAltitude: 2500,
            ftpAltitude: 1600,
            userFTP: 250,
            reference: .home,
            unitSystem: .metric
        )
        #expect(homeSummary.referenceFTP == 250)
        #expect(homeSummary.referenceFTPLabel == "Home FTP")
        #expect(homeSummary.localFTP < 250)
        
        // Hero subtitle stability: small GPS altitude jitter near home must not flicker
        #expect(AltitudeContextSummary.actualPowerSubtitle(
            actualPower: 201,
            currentAltitude: 1615,
            ftpAltitude: 1600,
            reference: .home
        ) == nil)
        
        // At 1600m with Sea Level reference, ACT subtitle stays present even at 0W (coasting)
        #expect(AltitudeContextSummary.actualPowerSubtitle(
            actualPower: 0,
            currentAltitude: 1600,
            ftpAltitude: 1600,
            reference: .seaLevel
        ) == "ACT 0W")
        
        // Traveling well above home altitude with Home reference shows raw ACT subtitle
        #expect(AltitudeContextSummary.actualPowerSubtitle(
            actualPower: 200,
            currentAltitude: 2500,
            ftpAltitude: 1600,
            reference: .home
        ) == "ACT 200W")
    }
    
    // MARK: - Dual Sensor Comparison Calculator & Overlay Metrics
    
    @Test func dualSensorComparisonBadgesFilterToSharedCapabilitiesAndComputeDeltas() {
        let settings = MockSettingsProvider()
        let recA = SessionRecorder(settings: settings)
        let recB = SessionRecorder(settings: settings)
        
        let trainerA = MockTrainer(name: "Trainer A")
        trainerA.capabilities = [.cyclingPower, .heartRate, .cadence]
        trainerA.cyclingPower = 260
        trainerA.heartRate = 152
        trainerA.cadence = 90
        
        let hrmOnlyB = MockTrainer(name: "HRM B")
        hrmOnlyB.capabilities = [.heartRate]
        hrmOnlyB.heartRate = 150
        hrmOnlyB.cyclingPower = nil
        hrmOnlyB.cadence = nil
        
        recA.powerSource = PowerSensor(peripheral: trainerA)
        recA.hrSource = HeartRateSensor(peripheral: trainerA)
        recA.cadenceSource = CadenceSensor(peripheral: trainerA)
        recB.hrSource = HeartRateSensor(peripheral: hrmOnlyB)
        
        // Set B has no power meter -> only HR Δ badge should appear (no misleading power delta)
        let hrOnlyBadges = SensorComparisonCalculator.liveBadges(recorderA: recA, recorderB: recB)
        #expect(hrOnlyBadges.map(\.id) == ["hr"])
        #expect(hrOnlyBadges[0].primaryText == "+2")
        #expect(hrOnlyBadges[0].severity == .good)
        
        // Add Power to Set B -> power badges appear alongside HR
        let powerB = MockTrainer(name: "Pedals B")
        powerB.capabilities = [.cyclingPower, .cadence]
        powerB.cyclingPower = 250
        powerB.cadence = 88
        recB.powerSource = PowerSensor(peripheral: powerB)
        recB.cadenceSource = CadenceSensor(peripheral: powerB)
        
        let dualBadges = SensorComparisonCalculator.liveBadges(recorderA: recA, recorderB: recB)
        #expect(dualBadges.map(\.id) == ["pwr3s", "lapPwr", "avgPwr", "hr", "cad"])
        #expect(dualBadges[0].primaryText == "+10W")
        #expect(dualBadges[0].secondaryText == "+4.0%")
        #expect(dualBadges[0].severity == .caution)
        
        // Row-level field deltas & severity thresholds
        let goodPower = SensorComparisonCalculator.fieldDelta(field: .power3s, valueA: 252, valueB: 250)
        #expect(goodPower.text == "+2W (+0.8%)")
        #expect(goodPower.severity == .good)
        
        let divergentPower = SensorComparisonCalculator.fieldDelta(field: .lapSlAvgPower, valueA: 270, valueB: 250)
        #expect(divergentPower.text == "+20W (+8.0%)")
        #expect(divergentPower.severity == .divergent)
        
        let sharedEnv = SensorComparisonCalculator.fieldDelta(field: .altitude, valueA: 1600, valueB: 1600)
        #expect(sharedEnv.text == "--")
        #expect(sharedEnv.severity == .neutral)
        
        let lapBadge = SensorComparisonCalculator.lapPowerDeltaBadge(avgPowerA: 255, avgPowerB: 250)
        #expect(lapBadge?.text == "Δ +5W (+2.0%)")
        #expect(lapBadge?.severity == .caution)
        
        // Dual overlay metric availability & extraction
        let metrics = DualOverlayMetric.availableMetrics(recorderA: recA, recorderB: recB)
        #expect(metrics == [.power, .heartRate, .cadence])
        let pt = Trackpoint(time: Date(), hr: 155, power: 265, cadence: 92)
        #expect(DualOverlayMetric.power.value(from: pt) == 265)
        #expect(DualOverlayMetric.heartRate.value(from: pt) == 155)
        #expect(DualOverlayMetric.cadence.value(from: pt) == 92)
    }
    
    // MARK: - Metric & Imperial Unit Formatting
    
    @Test func dataFieldFormattingRespectsMetricAndImperialUnitSystems() {
        // 10 m/s = 36.0 km/h = 22.4 mph
        #expect(DataFieldType.speed.unit(for: .metric) == "km/h")
        #expect(DataFieldType.speed.format(10.0, unitSystem: .metric) == "36.0")
        #expect(DataFieldType.speed.unit(for: .imperial) == "mph")
        #expect(DataFieldType.speed.format(10.0, unitSystem: .imperial) == "22.4")
        
        // 1609.344 m = 1.61 km = 1.00 mi
        #expect(DataFieldType.distance.unit(for: .metric) == "km")
        #expect(DataFieldType.distance.format(1609.344, unitSystem: .metric) == "1.61")
        #expect(DataFieldType.distance.unit(for: .imperial) == "mi")
        #expect(DataFieldType.distance.format(1609.344, unitSystem: .imperial) == "1.00")
        
        // 1000 m = 3281 ft
        #expect(DataFieldType.altitude.unit(for: .metric) == "m")
        #expect(DataFieldType.altitude.format(1000.0, unitSystem: .metric) == "1000")
        #expect(DataFieldType.altitude.unit(for: .imperial) == "ft")
        #expect(DataFieldType.altitude.format(1000.0, unitSystem: .imperial) == "3281")
        
        // Compact segmented picker labels stay concise
        #expect(FreeRideControlMode.resistance.shortLabel == "RES")
        #expect(FreeRideControlMode.power.shortLabel == "ERG")
        #expect(FreeRideControlMode.heartRate.shortLabel == "HR")
        
        // Cockpit mode segment labels stay untruncated and identifiers stay unique
        let identifiers = Set(FreeRideControlMode.allCases.map(\.cockpitIdentifier))
        #expect(identifiers.count == FreeRideControlMode.allCases.count)
        #expect(FreeRideControlMode.allCases.allSatisfy { !$0.cockpitCompactLabel.isEmpty && $0.cockpitCompactLabel.count <= 6 })
        #expect(FreeRideControlMode.allCases.allSatisfy { !$0.cockpitFullLabel.isEmpty && $0.cockpitFullLabel.count <= 12 })
    }
    
    // MARK: - Non-Destructive Summary Exit vs Discard
    
    @Test func completeSummaryPreservesSavedFilesWhileDiscardDeletesThem() throws {
        let settings = MockSettingsProvider()
        let errorManager = ErrorManager()
        let manager = WorkoutSessionManager(
            settings: settings,
            locationProvider: MockLocationProvider(),
            sessionTimer: SessionTimer(autoStartSystemTimer: false),
            recorderA: SessionRecorder(settings: settings),
            recorderB: SessionRecorder(settings: settings),
            errorManager: errorManager
        )
        let bluetooth = BluetoothManager(settings: settings, errorManager: errorManager, driver: MockBluetoothDriver())
        let (defaults, suiteName) = makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        
        let vm = WorkoutPlayerViewModel(workoutManager: manager, bluetoothManager: bluetooth, settings: settings, defaults: defaults)
        
        let keptFile = FileManager.default.temporaryDirectory.appendingPathComponent("kept_\(UUID().uuidString).fit")
        try Data("fit-data".utf8).write(to: keptFile)
        defer { try? FileManager.default.removeItem(at: keptFile) }
        
        manager.exportedFiles = [keptFile]
        #expect(vm.isSummaryState == true)
        
        vm.completeSummary()
        #expect(vm.isSummaryState == false)
        #expect(manager.exportedFiles.isEmpty)
        #expect(FileManager.default.fileExists(atPath: keptFile.path), "completeSummary() must keep exported files on disk")
        
        // Verify discardSession() deletes files
        let deletedFile = FileManager.default.temporaryDirectory.appendingPathComponent("deleted_\(UUID().uuidString).fit")
        try Data("fit-data".utf8).write(to: deletedFile)
        manager.exportedFiles = [deletedFile]
        
        vm.discardSession()
        #expect(!FileManager.default.fileExists(atPath: deletedFile.path), "discardSession() must delete exported files")
    }
    
    // MARK: - Sensor Persistence, Auto-Assignment & Cadence-Only Eligibility
    
    @Test func autoAssignsSingleSensorPersistsSelectionsAndSupportsCadenceOnly() {
        let settings = MockSettingsProvider()
        let errorManager = ErrorManager()
        let manager = WorkoutSessionManager(
            settings: settings,
            locationProvider: MockLocationProvider(),
            sessionTimer: SessionTimer(autoStartSystemTimer: false),
            recorderA: SessionRecorder(settings: settings),
            recorderB: SessionRecorder(settings: settings),
            errorManager: errorManager
        )
        let bluetooth = BluetoothManager(settings: settings, errorManager: errorManager, driver: MockBluetoothDriver())
        let (defaults, suiteName) = makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        
        let vm = WorkoutPlayerViewModel(workoutManager: manager, bluetoothManager: bluetooth, settings: settings, defaults: defaults)
        #expect(vm.hasAnyAssignedSensor == false)
        
        // Connect 1 virtual device -> unambiguous auto-assignment populates Set A and Control Source
        bluetooth.addSimulatedDevice(name: "Solo Trainer")
        guard let sim1 = bluetooth.peripherals.first as? SimulatedPeripheral else {
            Issue.record("Expected simulated trainer")
            return
        }
        defer { bluetooth.removeSimulatedDevice(id: sim1.id) }
        bluetooth.connect(peripheral: sim1)
        
        vm.applyRememberedAndAutoAssignSensors()
        #expect(vm.recorderA.hrSource?.id == sim1.id)
        #expect(vm.recorderA.powerSource?.id == sim1.id)
        #expect(vm.recorderA.cadenceSource?.id == sim1.id)
        #expect(vm.controlSource?.id == sim1.id)
        #expect(vm.hasAnyAssignedSensor == true)
        
        // Persist selections, then test restoration with 2 devices connected
        vm.persistSensorSelections()
        bluetooth.addSimulatedDevice(name: "Second Trainer")
        guard let sim2 = bluetooth.peripherals.last as? SimulatedPeripheral else {
            Issue.record("Expected second simulated trainer")
            return
        }
        defer { bluetooth.removeSimulatedDevice(id: sim2.id) }
        bluetooth.connect(peripheral: sim2)
        
        let vm2 = WorkoutPlayerViewModel(workoutManager: manager, bluetoothManager: bluetooth, settings: settings, defaults: defaults)
        vm2.recorderA.hrSource = nil
        vm2.recorderA.powerSource = nil
        vm2.recorderA.cadenceSource = nil
        vm2.controlSource = nil
        
        vm2.applyRememberedAndAutoAssignSensors()
        #expect(vm2.recorderA.hrSource?.id == sim1.id)
        #expect(vm2.controlSource?.id == sim1.id)
        
        // Cadence-only assignment satisfies hasAnyAssignedSensor
        vm2.clearAllSelections()
        #expect(vm2.hasAnyAssignedSensor == false)
        let cadenceOnly = MockTrainer()
        cadenceOnly.capabilities = [.cadence]
        vm2.recorderA.cadenceSource = CadenceSensor(peripheral: cadenceOnly)
        #expect(vm2.hasAnyAssignedSensor == true)
    }
    
    // MARK: - Auto-Start on Pedaling
    
    @Test func autoStartOnPedalingStartsRecordingOnlyWhenEnabled() {
        let settings = MockSettingsProvider()
        let timer = SessionTimer(autoStartSystemTimer: false)
        let manager = WorkoutSessionManager(
            settings: settings,
            locationProvider: MockLocationProvider(),
            sessionTimer: timer,
            recorderA: SessionRecorder(settings: settings),
            recorderB: SessionRecorder(settings: settings),
            errorManager: ErrorManager()
        )
        let trainer = MockTrainer()
        trainer.cyclingPower = 180
        manager.recorderA.powerSource = PowerSensor(peripheral: trainer)
        
        // Disabled -> stays in standby
        settings.autoStartOnPedaling = false
        manager.startWorkout(recA: manager.recorderA, recB: manager.recorderB, control: nil)
        timer.advanceOneSecond()
        #expect(manager.isRecording == false)
        
        // Enabled -> starts recording on first pedaling tick
        settings.autoStartOnPedaling = true
        timer.advanceOneSecond()
        #expect(manager.isRecording == true)
        manager.cancelSession()
    }
    
    // MARK: - WorkoutEditorViewModel Undo/Redo, Dirty Tracking & AI Undo
    
    @Test func editorSupportsUndoRedoDirtyStateAndRevertsAIToolEdits() async {
        let (defaults, suiteName) = makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let repo = WorkoutRepository.createForTesting(storageKey: "workouts", userDefaults: defaults)
        
        let initialStep = WorkoutStep(duration: 300, targetPowerPercent: 0.65, type: .warmup)
        let workout = StructuredWorkout(name: "Base", description: "Desc", steps: [initialStep])
        repo.add(workout)
        
        let vm = WorkoutEditorViewModel(workout: workout, repository: repo)
        #expect(vm.hasUnsavedChanges == false)
        #expect(vm.canUndo == false)
        #expect(vm.canRedo == false)
        
        // Add step -> dirty + undoable
        let addedStep = WorkoutStep(duration: 600, targetPowerPercent: 0.90, type: .work, targetCadence: 95)
        vm.addStep(addedStep)
        #expect(vm.hasUnsavedChanges == true)
        #expect(vm.canUndo == true)
        #expect(vm.steps.count == 2)
        
        // Undo restores clean state; Redo reapplies
        vm.undo()
        #expect(vm.steps.count == 1)
        #expect(vm.hasUnsavedChanges == false)
        #expect(vm.canRedo == true)
        
        vm.redo()
        #expect(vm.steps.count == 2)
        #expect(vm.steps[1].targetCadence == 95)
        
        // Save resets dirty state
        vm.save()
        #expect(vm.hasUnsavedChanges == false)
        
        // AI tool mutation creates a single undo checkpoint and human-readable summary
        let settings = MockSettingsProvider()
        settings.geminiApiKey = "key"
        let toolCall = AIToolCall(
            id: "t1",
            functionName: "update_steps",
            arguments: [
                "indices": AnyCodable([1]),
                "changes": AnyCodable(["targetPowerPercent": 1.05])
            ]
        )
        let provider = StubUsabilityLLMProvider(responses: [
            AIChatMessage(role: .assistant, content: "", toolCalls: [toolCall]),
            AIChatMessage(role: .assistant, content: "Bumped step 2 to 105%.")
        ])
        let coordinator = WorkoutAssistantCoordinator(viewModel: vm, settings: settings, provider: provider)
        
        await coordinator.sendUserMessage("Make step 2 harder")
        #expect(vm.steps[1].targetPowerPercent == 1.05)
        let toolMessage = coordinator.messages.first(where: { $0.role == .tool })
        #expect(toolMessage?.content == "Updated 1 step")
        
        // One tap Undo reverts AI mutation
        vm.undo()
        #expect(vm.steps[1].targetPowerPercent == 0.90)
    }
}
