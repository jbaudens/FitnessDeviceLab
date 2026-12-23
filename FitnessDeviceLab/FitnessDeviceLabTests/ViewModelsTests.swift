import Testing
import Foundation
import CoreBluetooth
@testable import FitnessDeviceLab

// MARK: - WorkoutEditorViewModel

@Suite("WorkoutEditorViewModel")
@MainActor
struct WorkoutEditorViewModelTests {
    
    @Test func validationAndSaveAddUpdateDeleteLifecycle() {
        let (defaults, suiteName) = makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let repo = WorkoutRepository.createForTesting(storageKey: "workouts", userDefaults: defaults)
        let initialCount = repo.allWorkouts.count
        
        // New workout starts invalid (no steps)
        let newVM = WorkoutEditorViewModel(workout: nil, repository: repo)
        #expect(newVM.isNewWorkout == true)
        #expect(newVM.canSave == false)
        
        // Adding a zero-duration step still fails validation
        newVM.addStep(WorkoutStep(duration: 0, targetPowerPercent: 0.7))
        #expect(newVM.canSave == false)
        
        // Whitespace-only name fails validation even with valid steps
        newVM.steps = [WorkoutStep(duration: 300, targetPowerPercent: 0.8)]
        newVM.name = "   \n  "
        #expect(newVM.canSave == false)
        
        // Deleting a brand-new unsaved workout is a safe no-op
        newVM.deleteWorkout()
        #expect(repo.allWorkouts.count == initialCount)
        
        // Valid save adds to repository
        newVM.name = "Threshold Builder"
        newVM.description = "2x10"
        #expect(newVM.canSave == true)
        newVM.save()
        #expect(repo.allWorkouts.count == initialCount + 1)
        
        // Editing existing workout updates in-place
        let saved = repo.allWorkouts.first(where: { $0.id == newVM.id })!
        let editVM = WorkoutEditorViewModel(workout: saved, repository: repo)
        #expect(editVM.isNewWorkout == false)
        editVM.name = "Threshold Builder v2"
        editVM.save()
        #expect(repo.allWorkouts.count == initialCount + 1)
        #expect(repo.allWorkouts.first(where: { $0.id == saved.id })?.name == "Threshold Builder v2")
        
        // Deleting existing workout removes it
        editVM.deleteWorkout()
        #expect(repo.allWorkouts.count == initialCount)
    }
    
    @Test func stepSelectionDuplicationDeletionAndReordering() {
        let (defaults, suiteName) = makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let repo = WorkoutRepository.createForTesting(storageKey: "workouts", userDefaults: defaults)
        
        let s0 = WorkoutStep(duration: 60, targetPowerPercent: 0.5, type: .warmup)
        let s1 = WorkoutStep(duration: 120, targetPowerPercent: 0.9, type: .work)
        let s2 = WorkoutStep(duration: 60, targetPowerPercent: 0.4, type: .recovery)
        let workout = StructuredWorkout(name: "Test", description: "", steps: [s0, s1, s2])
        
        let vm = WorkoutEditorViewModel(workout: workout, repository: repo)
        
        // Multi-select duplicate [s1, s2] inserts clones immediately after s2 with fresh IDs
        vm.duplicateSteps(ids: [s1.id, s2.id])
        #expect(vm.steps.count == 5)
        #expect(vm.steps[3].type == .work)
        #expect(vm.steps[4].type == .recovery)
        #expect(vm.steps[3].id != s1.id)
        #expect(vm.steps[4].id != s2.id)
        #expect(vm.selectedStepIDs == Set([vm.steps[3].id, vm.steps[4].id]))
        
        // Move newly duplicated pair left by 1
        let dupIDs = vm.selectedStepIDs
        let dupFirstID = vm.steps[3].id
        vm.moveStepsLeft(ids: dupIDs)
        #expect(vm.steps[2].id == dupFirstID)
        
        // Boundary guard: moving index 0 left does nothing
        vm.moveStepsLeft(ids: [vm.steps[0].id])
        #expect(vm.steps[0].id == s0.id)
        
        // Move single step right and verify right boundary guard
        let lastID = vm.steps.last!.id
        vm.moveStepsRight(ids: [lastID])
        #expect(vm.steps.last?.id == lastID)
        
        vm.moveStepsRight(ids: [s0.id])
        #expect(vm.steps[1].id == s0.id)
        
        // Deleting selected steps clears selection
        vm.selectedStepID = s0.id
        vm.selectedStepIDs = [s0.id, s1.id]
        vm.deleteSteps(ids: [s0.id, s1.id])
        #expect(vm.selectedStepID == nil)
        #expect(vm.selectedStepIDs.isEmpty)
        #expect(vm.steps.count == 3)
    }
}

// MARK: - WorkoutPlayerViewModel

@Suite("WorkoutPlayerViewModel")
@MainActor
struct WorkoutPlayerViewModelTests {
    
    private func makeSUT(clock: TestClock = TestClock()) -> (WorkoutPlayerViewModel, WorkoutSessionManager, MockBluetoothDriver) {
        let settings = MockSettingsProvider()
        let errorManager = ErrorManager()
        let timer = SessionTimer(autoStartSystemTimer: false, now: clock.now)
        let manager = WorkoutSessionManager(
            settings: settings,
            locationProvider: MockLocationProvider(),
            sessionTimer: timer,
            recorderA: SessionRecorder(settings: settings, now: clock.now),
            recorderB: SessionRecorder(settings: settings, now: clock.now),
            errorManager: errorManager,
            now: clock.now
        )
        let driver = MockBluetoothDriver(state: .poweredOn)
        let bluetooth = BluetoothManager(settings: settings, errorManager: errorManager, driver: driver)
        let vm = WorkoutPlayerViewModel(workoutManager: manager, bluetoothManager: bluetooth, settings: settings, now: clock.now)
        return (vm, manager, driver)
    }
    
    @Test func downsamplePreservesSmallArraysAndAveragesLongSessionsWithoutUpwardBias() {
        let (vm, _, _) = makeSUT()
        let start = Date(timeIntervalSince1970: 1_710_792_000)
        
        // Below threshold -> returned unchanged
        let small = (0..<100).map { Trackpoint(time: start.addingTimeInterval(Double($0)), power: 200) }
        #expect(vm.downsample(small, targetCount: 500).count == 100)
        
        // 1500s (25 min) -> 5s buckets (~300 points) with symmetric ±15W ERG oscillation around 200W.
        // Bucket averaging must remain centered at 200W rather than drifting upward toward per-bucket peaks.
        let noisePattern = [-15, -5, 0, 5, 15]
        let longPoints: [Trackpoint] = (0..<1500).map { i in
            let power = 200 + noisePattern[i % noisePattern.count]
            let dfa: Double? = (i == 102) ? 0.72 : nil
            return Trackpoint(time: start.addingTimeInterval(Double(i)), hr: 140, power: power, dfaAlpha1: dfa)
        }
        let downsampled = vm.downsample(longPoints, targetCount: 500)
        #expect(downsampled.count < longPoints.count)
        #expect(downsampled.count <= 500)
        
        let downsampledPowers = downsampled.dropLast().compactMap(\.power)
        let avgDownsampledPower = Double(downsampledPowers.reduce(0, +)) / Double(downsampledPowers.count)
        #expect(abs(avgDownsampledPower - 200.0) < 1.0, "Downsampled power trace should stay centered at 200W without upward bias")
        #expect(downsampled.contains(where: { $0.dfaAlpha1 != nil }), "DFA a1 point should be preserved in its bucket")
        #expect(downsampled.last?.id == longPoints.last?.id, "Absolute last point must always be included")
        
        // Ultra-long 12-hour ride -> 60s bucket cap
        let ultraLong = (0..<43_200).map { i in
            Trackpoint(time: start.addingTimeInterval(Double(i)), power: 180)
        }
        let ultraDownsampled = vm.downsample(ultraLong, targetCount: 500)
        #expect(ultraDownsampled.count < 1000)
        #expect(ultraDownsampled.last?.id == ultraLong.last?.id)
    }
    
    @Test func throttledDownsampleRespectsClockAndClearsWhenEmpty() {
        let clock = TestClock()
        let (vm, _, _) = makeSUT(clock: clock)
        let start = clock.current
        
        vm.recorderA.trackpoints = [Trackpoint(time: start, power: 200)]
        vm.throttledDownsample()
        #expect(vm.chartPointsA.count == 1)
        
        // Within 1.0s throttle window -> ignored
        clock.advance(by: 0.4)
        vm.recorderA.trackpoints.append(Trackpoint(time: start.addingTimeInterval(1), power: 220))
        vm.throttledDownsample()
        #expect(vm.chartPointsA.count == 1)
        
        // Past 1.0s throttle window -> updates
        clock.advance(by: 0.7)
        vm.throttledDownsample()
        #expect(vm.chartPointsA.count == 2)
        
        // Clearing both recorders bypasses throttle and immediately empties cache
        vm.recorderA.trackpoints.removeAll()
        vm.throttledDownsample()
        #expect(vm.chartPointsA.isEmpty)
        #expect(vm.chartPointsB.isEmpty)
    }
    
    @Test func sensorFilteringDeviceNamesStateFlagsAndFormatting() {
        let (vm, manager, driver) = makeSUT()
        
        let connectedHRM = MockTrainer(name: "Polar H10")
        connectedHRM.capabilities = [.heartRate]
        connectedHRM.cadence = nil
        connectedHRM.cyclingPower = nil
        connectedHRM.isConnected = true
        
        let disconnectedPower = MockTrainer(name: "Offline Power")
        disconnectedPower.capabilities = [.cyclingPower]
        disconnectedPower.isConnected = false
        
        let connectedTrainer = MockTrainer(name: "Stages SB20")
        connectedTrainer.capabilities = [.cyclingPower, .cadence, .fitnessMachine]
        connectedTrainer.isConnected = true
        
        driver.peripherals = [connectedHRM, disconnectedPower, connectedTrainer]
        driver.onUpdate?()
        
        #expect(vm.availableHRSensors.map(\.name) == ["Polar H10"])
        #expect(vm.availablePowerSensors.map(\.name) == ["Stages SB20"])
        #expect(vm.availableCadenceSensors.map(\.name) == ["Stages SB20"])
        #expect(vm.availableTrainers.map(\.name) == ["Stages SB20"])
        
        #expect(vm.deviceNames(recorder: vm.recorderA) == "No Sensors")
        vm.recorderA.hrSource = HeartRateSensor(peripheral: connectedHRM)
        vm.recorderA.powerSource = PowerSensor(peripheral: connectedTrainer)
        vm.recorderA.cadenceSource = CadenceSensor(peripheral: connectedTrainer)
        #expect(vm.deviceNames(recorder: vm.recorderA) == "Polar H10 + Stages SB20")
        
        // State flags
        #expect(vm.isActiveState == false)
        #expect(vm.isSummaryState == false)
        
        vm.controlSource = ControllableTrainer(peripheral: connectedTrainer)
        vm.loadWorkout()
        #expect(vm.isActiveState == true)
        #expect(vm.isSummaryState == false)
        
        manager.cancelSession()
        manager.exportedFiles = [URL(fileURLWithPath: "/tmp/dummy.fit")]
        #expect(vm.isSummaryState == true)
        #expect(vm.isActiveState == false)
        
        vm.clearAllSelections()
        #expect(vm.hrA == nil)
        #expect(vm.powerA == nil)
        #expect(vm.controlSource == nil)
        #expect(manager.selectedWorkout == nil)
        
        #expect(vm.formatDuration(0) == "00:00")
        #expect(vm.formatDuration(65) == "01:05")
        #expect(vm.formatDuration(3661) == "61:01")
    }
}

// MARK: - LibraryViewModel

@Suite("LibraryViewModel")
@MainActor
struct LibraryViewModelTests {
    
    @Test func filtersSearchSortAndSelectionBehavior() {
        let (defaults, suiteName) = makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let repo = WorkoutRepository.createForTesting(storageKey: "workouts", userDefaults: defaults)
        
        // Clear seeded defaults so assertions are exact
        for existing in repo.allWorkouts { repo.delete(existing) }
        
        let pwrZ4 = StructuredWorkout(
            name: "Alpha Threshold",
            description: "Sustained lactate effort",
            steps: [WorkoutStep(duration: 1800, targetPowerPercent: 0.98, type: .work)]
        )
        let hrZ2 = StructuredWorkout(
            name: "Beta Aerobic",
            description: "Easy heart rate cruise",
            steps: [WorkoutStep(duration: 3600, targetHeartRatePercent: 0.85, type: .work)]
        )
        let hybridZ5 = StructuredWorkout(
            name: "Gamma VO2",
            description: "Mixed power and HR repeats",
            steps: [
                WorkoutStep(duration: 300, targetPowerPercent: 1.15, type: .work),
                WorkoutStep(duration: 300, targetHeartRatePercent: 0.78, type: .recovery)
            ]
        )
        repo.add(pwrZ4)
        repo.add(hrZ2)
        repo.add(hybridZ5)
        
        let settings = MockSettingsProvider()
        let manager = WorkoutSessionManager(
            settings: settings,
            locationProvider: MockLocationProvider(),
            sessionTimer: SessionTimer(autoStartSystemTimer: false),
            recorderA: SessionRecorder(settings: settings),
            recorderB: SessionRecorder(settings: settings),
            errorManager: ErrorManager()
        )
        let nav = NavigationManager()
        let vm = LibraryViewModel(repository: repo, workoutManager: manager, settings: settings, navigationManager: nav)
        
        // Search by description (case-insensitive)
        vm.searchText = "LACTATE"
        #expect(vm.filteredWorkouts.map(\.id) == [pwrZ4.id])
        vm.searchText = ""
        
        // Metric filters
        vm.selectedMetricFilter = .power
        #expect(vm.filteredWorkouts.map(\.id) == [pwrZ4.id])
        vm.selectedMetricFilter = .heartRate
        #expect(vm.filteredWorkouts.map(\.id) == [hrZ2.id])
        vm.selectedMetricFilter = .hybrid
        #expect(vm.filteredWorkouts.map(\.id) == [hybridZ5.id])
        vm.selectedMetricFilter = nil
        
        // Zone filter
        vm.selectedZoneFilter = .z5
        #expect(vm.filteredWorkouts.map(\.id) == [hybridZ5.id])
        vm.selectedZoneFilter = nil
        
        // Sort by duration ascending & descending
        vm.sortOrder = .duration
        vm.sortAscending = true
        #expect(vm.filteredWorkouts.map(\.id) == [hybridZ5.id, pwrZ4.id, hrZ2.id])
        vm.sortAscending = false
        #expect(vm.filteredWorkouts.map(\.id) == [hrZ2.id, pwrZ4.id, hybridZ5.id])
        
        // Sort by intensity ascending
        vm.sortOrder = .intensity
        vm.sortAscending = true
        #expect(vm.filteredWorkouts.first?.id == hrZ2.id)
        
        // Select workout when idle assigns selectedWorkout and navigates to workout tab
        vm.selectWorkout(pwrZ4)
        #expect(manager.selectedWorkout?.id == pwrZ4.id)
        #expect(nav.selectedTab == .workout)
        
        // Delete workout removes from repository
        vm.deleteWorkout(hrZ2)
        #expect(repo.allWorkouts.count == 2)
    }
}

// MARK: - DevicesViewModel & SettingsViewModel

@Suite("DevicesAndSettingsViewModels")
@MainActor
struct DevicesAndSettingsViewModelTests {
    
    @Test func devicesViewModelDelegatesScanSimulationToggleAndAdaptors() {
        let settings = MockSettingsProvider()
        let driver = MockBluetoothDriver(state: .poweredOn)
        let bluetooth = BluetoothManager(settings: settings, errorManager: ErrorManager(), driver: driver)
        let vm = DevicesViewModel(bluetoothManager: bluetooth)
        
        vm.startScanning()
        #expect(vm.isScanning == true)
        vm.stopScanning()
        #expect(vm.isScanning == false)
        
        vm.addSimulatedDevice(name: "Virtual 1")
        #expect(vm.peripherals.count == 1)
        let sim = vm.peripherals[0]
        #expect(sim.isConnected == false)
        
        // Toggle connects then disconnects
        vm.toggleConnection(for: sim)
        #expect(sim.isConnected == true)
        vm.toggleConnection(for: sim)
        #expect(sim.isConnected == false)
        
        // Adaptors reflect capabilities
        #expect(vm.hrSensor(for: sim) != nil)
        #expect(vm.powerSensor(for: sim) != nil)
        #expect(vm.cadenceSensor(for: sim) != nil)
        #expect(vm.controllableTrainer(for: sim) != nil)
        
        vm.removeSimulatedDevice(id: sim.id)
        #expect(vm.peripherals.isEmpty)
    }
    
    @Test func settingsViewModelToggleOverrideAndResetToDefaults() {
        let (defaults, suiteName) = makeIsolatedUserDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let secretStore = InMemorySecretStore()
        
        let settings = SettingsManager(defaults: defaults, secretStore: secretStore)
        settings.setUserFTP(310)
        settings.setUserWeight(68)
        settings.setMaxHR(195)
        settings.setUserLTHR(175)
        settings.setFTPAltitude(1600)
        settings.setAltitudeOverride(1500)
        settings.setGeminiApiKey("secret-key")
        
        let vm = SettingsViewModel(settings: settings)
        #expect(vm.useAltitudeOverride == true)
        
        // Turning off clears override
        vm.updateAltitudeOverrideToggle(false)
        #expect(settings.altitudeOverride == nil)
        
        // Turning back on defaults to 0
        vm.updateAltitudeOverrideToggle(true)
        #expect(settings.altitudeOverride == 0)
        
        // Reset restores all defaults and removes secret from store
        vm.resetToDefaults()
        #expect(settings.userFTP == 250)
        #expect(settings.userWeight == 75)
        #expect(settings.maxHR == 190)
        #expect(settings.userLTHR == 170)
        #expect(settings.ftpAltitude == 0)
        #expect(settings.altitudeOverride == nil)
        #expect(settings.geminiApiKey == nil)
        #expect(secretStore.readString(service: "com.fitnessdevicelab.gemini", account: "api_key") == nil)
        #expect(vm.useAltitudeOverride == false)
    }
}
