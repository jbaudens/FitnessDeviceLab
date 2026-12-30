import SwiftUI
import CoreBluetooth

@main
struct FitnessDeviceLabApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var settingsManager: SettingsManager
    @State private var workoutManager: WorkoutSessionManager
    @State private var bluetoothManager: BluetoothManager
    @State private var errorManager: ErrorManager
    @State private var navigationManager: NavigationManager
    @State private var workoutRepository: WorkoutRepository
    @State private var profileRepository: ActivityProfileRepository
    
    @State private var devicesViewModel: DevicesViewModel
    @State private var workoutPlayerViewModel: WorkoutPlayerViewModel
    @State private var historyViewModel: HistoryViewModel
    
    private let locationProvider: any LocationProvider
    private let sessionTimer: SessionTimer

    init() {
        let args = ProcessInfo.processInfo.arguments
        let isUITesting = args.contains("-UITesting")
        let isUnitTestHost = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil && !isUITesting
        let shouldIsolate = isUITesting || isUnitTestHost
        
        let error = ErrorManager()
        let settings: SettingsManager
        let repository: WorkoutRepository
        let profiles: ActivityProfileRepository
        let location: any LocationProvider
        let timer: SessionTimer
        let bluetooth: BluetoothManager
        let exportDir: URL?
        let playerDefaults: UserDefaults
        let historyStore: SessionHistoryStore
        let plannedStore: PlannedWorkoutStore
        
        if shouldIsolate {
            let suiteName = isUITesting ? "com.fitnessdevicelab.uitests" : "com.fitnessdevicelab.unittesthost"
            let isolatedDefaults = UserDefaults(suiteName: suiteName) ?? .standard
            if isUnitTestHost || args.contains("-ResetState") {
                isolatedDefaults.removePersistentDomain(forName: suiteName)
            }
            playerDefaults = isolatedDefaults
            let historyDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("FitnessDeviceLabHistory-\(suiteName)", isDirectory: true)
            if isUnitTestHost || args.contains("-ResetState") {
                try? FileManager.default.removeItem(at: historyDir)
            }
            historyStore = SessionHistoryStore(directory: historyDir)
            let plannedURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("FitnessDeviceLabIntervalsPlanned-\(suiteName).json")
            if isUnitTestHost || args.contains("-ResetState") {
                try? FileManager.default.removeItem(at: plannedURL)
            }
            plannedStore = PlannedWorkoutStore(fileURL: plannedURL)
            
            settings = SettingsManager(defaults: isolatedDefaults, secretStore: InMemorySecretStore())
            repository = WorkoutRepository.createForTesting(
                storageKey: "com.fitnessdevicelab.workouts.\(suiteName)",
                userDefaults: isolatedDefaults
            )
            let profilesURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("FitnessDeviceLabProfiles-\(suiteName).json")
            if isUnitTestHost || args.contains("-ResetState") {
                try? FileManager.default.removeItem(at: profilesURL)
            }
            profiles = ActivityProfileRepository.createForTesting(fileURL: profilesURL)
            location = NoOpLocationProvider()
            timer = SessionTimer(autoStartSystemTimer: isUITesting)
            bluetooth = BluetoothManager(
                settings: settings,
                errorManager: error,
                driver: NoOpBluetoothDriver(state: .poweredOn)
            )
            bluetooth.deterministicSimulation = true
            exportDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("FitnessDeviceLabExports-\(suiteName)", isDirectory: true)
            if let exportDir {
                try? FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)
            }
            
            if isUITesting && args.contains("-SeedVirtualDevices") {
                bluetooth.addSimulatedDevice(name: "Virtual Trainer 1")
                bluetooth.addSimulatedDevice(name: "Virtual Trainer 2")
                for peripheral in bluetooth.peripherals {
                    bluetooth.connect(peripheral: peripheral)
                }
            }
        } else {
            settings = SettingsManager()
            repository = .shared
            profiles = .shared
            location = LocationManager()
            timer = SessionTimer()
            bluetooth = BluetoothManager(settings: settings, errorManager: error)
            exportDir = nil
            playerDefaults = .standard
            historyStore = .shared
            plannedStore = .shared
        }
        
        let recorderA = SessionRecorder(settings: settings, exportDirectory: exportDir)
        let recorderB = SessionRecorder(settings: settings, exportDirectory: exportDir)
        let workout = WorkoutSessionManager(
            settings: settings,
            locationProvider: location,
            sessionTimer: timer,
            recorderA: recorderA,
            recorderB: recorderB,
            errorManager: error,
            recoveryStore: shouldIsolate ? nil : .shared
        )
        
        self.locationProvider = location
        self.sessionTimer = timer
        self._errorManager = State(initialValue: error)
        self._settingsManager = State(initialValue: settings)
        self._workoutManager = State(initialValue: workout)
        self._bluetoothManager = State(initialValue: bluetooth)
        self._workoutRepository = State(initialValue: repository)
        self._profileRepository = State(initialValue: profiles)
        
        let nav = NavigationManager()
        self._navigationManager = State(initialValue: nav)
        self._devicesViewModel = State(initialValue: DevicesViewModel(bluetoothManager: bluetooth))
        self._workoutPlayerViewModel = State(initialValue: WorkoutPlayerViewModel(
            workoutManager: workout,
            bluetoothManager: bluetooth,
            settings: settings,
            defaults: playerDefaults,
            historyStore: historyStore
        ))
        self._historyViewModel = State(initialValue: HistoryViewModel(
            historyStore: historyStore,
            settings: settings,
            plannedStore: plannedStore,
            workoutRepository: repository,
            onLoadPlannedWorkout: { plannedWorkout in
                if workout.isRecording {
                    error.report(.workout(.failedToStart("Stop the active workout before loading a planned workout.")))
                    nav.selectedTab = .workout
                    return
                }
                workout.selectedWorkout = plannedWorkout
                nav.selectedTab = .workout
            },
            onOpenSettings: {
                nav.selectedTab = .settings
            }
        ))
    }

    var body: some Scene {
        WindowGroup {
            ContentView(
                navigationManager: navigationManager,
                devicesViewModel: devicesViewModel,
                workoutPlayerViewModel: workoutPlayerViewModel,
                historyViewModel: historyViewModel,
                workoutManager: workoutManager,
                settingsManager: settingsManager,
                workoutRepository: workoutRepository,
                profileRepository: profileRepository
            )
            .environment(errorManager)
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .inactive || newPhase == .background {
                    Task {
                        await BLEDiagnosticsLogger.shared.flushNow()
                    }
                }
            }
        }
    }
}

/// Hardware-free `BluetoothDriver` used during unit-test host startup and UI test runs.
internal final class NoOpBluetoothDriver: BluetoothDriver {
    var state: CBManagerState
    var isScanning: Bool = false
    var peripherals: [any SensorPeripheral] = []
    var onUpdate: (() -> Void)?
    var onError: ((AppError.BluetoothError) -> Void)?
    
    init(state: CBManagerState = .poweredOn) {
        self.state = state
    }
    
    func startScanning() {
        isScanning = true
        onUpdate?()
    }
    
    func stopScanning() {
        isScanning = false
        onUpdate?()
    }
    
    func connect(peripheral: any SensorPeripheral) {}
    func disconnect(peripheral: any SensorPeripheral) {}
}

/// Hardware-free `LocationProvider` used during unit-test host startup and UI test runs.
internal final class NoOpLocationProvider: LocationProvider {
    var currentAltitude: Double? = nil
}
