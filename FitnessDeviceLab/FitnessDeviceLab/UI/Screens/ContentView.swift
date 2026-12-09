import SwiftUI

struct ContentView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Bindable var navigationManager: NavigationManager
    @Bindable var devicesViewModel: DevicesViewModel
    @Bindable var workoutPlayerViewModel: WorkoutPlayerViewModel
    
    let workoutManager: WorkoutSessionManager
    let settingsManager: SettingsManager
    var workoutRepository: WorkoutRepository = .shared
    
    @Environment(ErrorManager.self) private var errorManager

    var body: some View {
        Group {
            if horizontalSizeClass == .compact {
                tabRoot
            } else {
                splitRoot
            }
        }
        .onChange(of: workoutPlayerViewModel.isActiveState) { _, isActive in
            navigationManager.isWorkoutActive = isActive
        }
        .alert(
            item: Binding(
                get: { errorManager.currentError.map { IdentifiableError(id: errorManager.currentErrorID, error: $0) } },
                set: { _ in errorManager.dismiss() }
            )
        ) { wrapper in
            Alert(
                title: Text("Error"),
                message: Text(wrapper.error.localizedDescription),
                dismissButton: .default(Text("OK"))
            )
        }
    }

    private var compactTabSelection: Binding<AppTab> {
        Binding(
            get: { navigationManager.selectedTab ?? .devices },
            set: { navigationManager.selectedTab = $0 }
        )
    }

    private var tabRoot: some View {
        TabView(selection: compactTabSelection) {
            // Tab 1: Devices
            NavigationStack {
                DevicesTabView(viewModel: devicesViewModel)
            }
            .tabItem {
                Label("Devices", systemImage: "antenna.radiowaves.left.and.right")
            }
            .tag(AppTab.devices)
            .accessibilityIdentifier("tab_devices")

            // Tab 2: Library
            libraryTab
                .tabItem {
                    Label("Library", systemImage: "books.vertical")
                }
                .tag(AppTab.library)
                .accessibilityIdentifier("tab_library")

            // Tab 3: Workout
            NavigationStack {
                WorkoutPlayerView(viewModel: workoutPlayerViewModel)
            }
            .tabItem {
                Label("Workout", systemImage: "play.circle")
            }
            .tag(AppTab.workout)
            .accessibilityIdentifier("tab_workout")

            // Tab 4: Settings
            NavigationStack {
                SettingsView(settings: settingsManager)
            }
            .tabItem {
                Label("Settings", systemImage: "gear")
            }
            .tag(AppTab.settings)
            .accessibilityIdentifier("tab_settings")
        }
    }

    private var splitRoot: some View {
        NavigationSplitView(columnVisibility: $navigationManager.sidebarVisibility) {
            List(AppTab.allCases, selection: $navigationManager.selectedTab) { tab in
                NavigationLink(value: tab) {
                    Label(tab.rawValue, systemImage: tab.icon)
                        .accessibilityIdentifier("tab_\(tab.rawValue.lowercased())")
                }
            }
            .navigationTitle("Lab Dashboard")
            .accessibilityIdentifier("sidebar_column")
        } detail: {
            if let tab = navigationManager.selectedTab {
                detailView(for: tab)
                    .accessibilityIdentifier("detail_column")
            } else {
                Text("Select a tab")
                    .font(.title)
                    .foregroundColor(.secondary)
            }
        }
    }

    @ViewBuilder
    private func detailView(for tab: AppTab) -> some View {
        switch tab {
        case .devices:
            NavigationStack {
                DevicesTabView(viewModel: devicesViewModel)
            }
        case .library:
            libraryTab
        case .workout:
            NavigationStack {
                WorkoutPlayerView(viewModel: workoutPlayerViewModel)
            }
        case .settings:
            NavigationStack {
                SettingsView(settings: settingsManager)
            }
        }
    }
    
    private var libraryTab: some View {
        NavigationStack(path: $navigationManager.libraryPath) {
            WorkoutLibraryView(
                repository: workoutRepository,
                workoutManager: workoutManager,
                settings: settingsManager,
                navigationManager: navigationManager
            )
            .navigationDestination(for: WorkoutNavigationRoute.self) { route in
                switch route {
                case .detail(let workoutID):
                    WorkoutDetailView(
                        workoutID: workoutID,
                        repository: workoutRepository,
                        userFTP: settingsManager.userFTP,
                        userLTHR: Double(settingsManager.userLTHR),
                        onSelect: { selected in
                            if workoutManager.isRecording {
                                errorManager.report(.workout(.failedToStart("Stop the active workout before selecting a different workout.")))
                                navigationManager.selectedTab = .workout
                                return
                            }
                            workoutManager.selectedWorkout = selected
                            navigationManager.selectedTab = .workout
                        },
                        onEdit: {
                            let workout = workoutRepository.allWorkouts.first(where: { $0.id == workoutID })
                            navigationManager.navigateToWorkoutEditor(workout)
                        }
                    )
                case .editor(let workoutID):
                    let workout = workoutID.flatMap { id in workoutRepository.allWorkouts.first(where: { $0.id == id }) }
                    WorkoutEditorView(
                        workout: workout,
                        repository: workoutRepository,
                        settings: settingsManager,
                        onSaved: { saved in
                            if workoutManager.selectedWorkout?.id == saved.id && !workoutManager.isRecording {
                                workoutManager.selectedWorkout = saved
                            }
                        },
                        onDeleted: { deletedID in
                            if workoutManager.selectedWorkout?.id == deletedID && !workoutManager.isRecording {
                                workoutManager.selectedWorkout = nil
                            }
                            navigationManager.libraryPath = NavigationPath()
                        }
                    )
                }
            }
        }
    }
}

/// A wrapper to make AppError Identifiable for .alert(item:)
struct IdentifiableError: Identifiable {
    let id: UUID
    let error: AppError
}

#Preview {
    let settings = SettingsManager()
    let locationManager = LocationManager()
    let timer = SessionTimer()
    let errorManager = ErrorManager()
    let recorderA = SessionRecorder(settings: settings)
    let recorderB = SessionRecorder(settings: settings)
    let manager = WorkoutSessionManager(
        settings: settings, 
        locationProvider: locationManager, 
        sessionTimer: timer,
        recorderA: recorderA,
        recorderB: recorderB,
        errorManager: errorManager
    )
    let bluetooth = BluetoothManager(settings: settings, errorManager: errorManager)
    
    let devicesVM = DevicesViewModel(bluetoothManager: bluetooth)
    let workoutVM = WorkoutPlayerViewModel(workoutManager: manager, bluetoothManager: bluetooth, settings: settings)
    let navigationManager = NavigationManager()
    
    ContentView(
        navigationManager: navigationManager,
        devicesViewModel: devicesVM,
        workoutPlayerViewModel: workoutVM,
        workoutManager: manager,
        settingsManager: settings
    )
    .environment(ErrorManager())
}
