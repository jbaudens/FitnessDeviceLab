import SwiftUI

struct ContentView: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Bindable var navigationManager: NavigationManager
    @Bindable var devicesViewModel: DevicesViewModel
    @Bindable var workoutPlayerViewModel: WorkoutPlayerViewModel
    @Bindable var historyViewModel: HistoryViewModel
    
    let workoutManager: WorkoutSessionManager
    let settingsManager: SettingsManager
    var workoutRepository: WorkoutRepository = .shared
    var profileRepository: ActivityProfileRepository? = nil
    
    @Environment(ErrorManager.self) private var errorManager

    var body: some View {
        ZStack(alignment: .top) {
            Group {
                if horizontalSizeClass == .compact {
                    tabRoot
                } else {
                    splitRoot
                }
            }
            
            // Non-blocking error banner during active workouts so transient BLE hiccups never block the cockpit
            if workoutPlayerViewModel.isActiveState, let activeError = errorManager.currentError {
                activeWorkoutErrorBanner(error: activeError)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(10)
            }
        }
        .animation(.spring(response: 0.3), value: errorManager.currentErrorID)
        .onChange(of: workoutPlayerViewModel.isActiveState, initial: true) { _, isActive in
            navigationManager.isWorkoutActive = isActive
            ScreenWakeManager.shared.setKeepAwake(isActive)
        }
        .task(id: errorManager.currentErrorID) {
            guard workoutPlayerViewModel.isActiveState, errorManager.currentError != nil else { return }
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            errorManager.dismiss()
        }
        .alert(
            item: Binding<IdentifiableError?>(
                get: {
                    guard !workoutPlayerViewModel.isActiveState else { return nil }
                    return errorManager.currentError.map { IdentifiableError(id: errorManager.currentErrorID, error: $0) }
                },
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
    
    @ViewBuilder
    private func activeWorkoutErrorBanner(error: AppError) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.white)
            Text(error.localizedDescription)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.white)
                .lineLimit(2)
            Spacer(minLength: 4)
            Button {
                errorManager.dismiss()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .foregroundColor(.white.opacity(0.9))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss error")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.red.opacity(0.92))
        .cornerRadius(14)
        .shadow(color: .black.opacity(0.2), radius: 6, y: 3)
        .padding(.horizontal)
        .padding(.top, 8)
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
                WorkoutPlayerView(
                    viewModel: workoutPlayerViewModel,
                    profileRepository: profileRepository,
                    onNavigateToDevices: { navigationManager.selectedTab = .devices }
                )
            }
            .tabItem {
                Label("Workout", systemImage: "play.circle")
            }
            .tag(AppTab.workout)
            .accessibilityIdentifier("tab_workout")

            // Tab 4: History
            NavigationStack {
                HistoryTabView(viewModel: historyViewModel)
            }
            .tabItem {
                Label("History", systemImage: "clock.arrow.circlepath")
            }
            .tag(AppTab.history)
            .accessibilityIdentifier("tab_history")

            // Tab 5: Settings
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
                WorkoutPlayerView(
                    viewModel: workoutPlayerViewModel,
                    profileRepository: profileRepository,
                    onNavigateToDevices: { navigationManager.selectedTab = .devices }
                )
            }
        case .history:
            NavigationStack {
                HistoryTabView(viewModel: historyViewModel)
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
                        },
                        onOpenSettings: {
                            navigationManager.selectedTab = .settings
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
    let historyVM = HistoryViewModel(historyStore: SessionHistoryStore.shared, settings: settings)
    let navigationManager = NavigationManager()
    
    ContentView(
        navigationManager: navigationManager,
        devicesViewModel: devicesVM,
        workoutPlayerViewModel: workoutVM,
        historyViewModel: historyVM,
        workoutManager: manager,
        settingsManager: settings
    )
    .environment(ErrorManager())
}
