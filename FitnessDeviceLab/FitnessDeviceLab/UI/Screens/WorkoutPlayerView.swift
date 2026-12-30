import SwiftUI

struct WorkoutPlayerView: View {
    @Bindable var viewModel: WorkoutPlayerViewModel
    var profileRepository: ActivityProfileRepository? = nil
    var onNavigateToDevices: (() -> Void)? = nil
    
    var body: some View {
        WorkoutPlayerContentView(
            viewModel: viewModel,
            profileRepository: profileRepository,
            onNavigateToDevices: onNavigateToDevices
        )
    }
}

// MARK: - Previews

#Preview("Free Ride") {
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
    
    let viewModel = WorkoutPlayerViewModel(workoutManager: manager, bluetoothManager: bluetooth, settings: settings)
    
    // Setup some mock data for Free Ride
    let _ = {
        manager.isLoaded = true
        manager.isRecording = true
        timer.resume()
        for _ in 0..<1200 { timer.advanceOneSecond() }
        
        let now = Date()
        for i in 0..<1200 {
            let pt = Trackpoint(
                time: now.addingTimeInterval(Double(i)),
                hr: 130 + Int(sin(Double(i)/30.0) * 10),
                power: 220 + Int(cos(Double(i)/30.0) * 40)
            )
            manager.recorderA.trackpoints.append(pt)
        }
        manager.freeRideControlMode = .power
        manager.manualTargetPower = 220
        return true
    }()
    
    NavigationStack {
        WorkoutPlayerView(viewModel: viewModel)
    }
}

#Preview("Structured Workout") {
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
    
    let workout = StructuredWorkout(
        name: "Power Pyramids",
        description: "Classic intervals",
        steps: [
            WorkoutStep(duration: 300, targetPowerPercent: 0.5),
            WorkoutStep(duration: 300, targetPowerPercent: 0.7),
            WorkoutStep(duration: 300, targetPowerPercent: 0.9),
            WorkoutStep(duration: 300, targetPowerPercent: 0.7),
            WorkoutStep(duration: 300, targetPowerPercent: 0.5)
        ]
    )
    
    let viewModel = WorkoutPlayerViewModel(workoutManager: manager, bluetoothManager: bluetooth, settings: settings)
    
    // Setup some mock data for Workout
    let _ = {
        manager.selectedWorkout = workout
        manager.isLoaded = true
        manager.isRecording = true
        timer.resume()
        for _ in 0..<750 { timer.advanceOneSecond() }
        manager.currentStepIndex = 2
        manager.timeInStep = 150
        
        let now = Date()
        for i in 0..<750 {
            let pt = Trackpoint(
                time: now.addingTimeInterval(Double(i)),
                hr: 120 + Int(Double(i)/10.0),
                power: 200 + Int(sin(Double(i)/20.0) * 20)
            )
            manager.recorderA.trackpoints.append(pt)
        }
        return true
    }()
    
    NavigationStack {
        WorkoutPlayerView(viewModel: viewModel)
    }
}

#Preview("Session Summary Card") {
    let settings = SettingsManager()
    let engine = DataFieldEngine(settings: settings)
    let _ = {
        engine.liveStandard.instant = 250
        engine.currentHR = 145
        return true
    }()
    
    SessionSummaryCard(files: [], engine: engine)
        .padding()
}

#Preview("Interaction Cockpit - Free Ride") {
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
    InteractionCockpit(workoutManager: manager)
        .padding()
}

#Preview("Workout Target Header") {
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
    let workout = StructuredWorkout(
        name: "Threshold Intervals",
        description: "Hard work",
        steps: [
            WorkoutStep(duration: 600, targetPowerPercent: 0.95)
        ]
    )
    
    let _ = {
        manager.selectedWorkout = workout
        manager.isRecording = true
        timer.resume()
        for _ in 0..<120 { timer.advanceOneSecond() }
        manager.timeInStep = 120
        return true
    }()
    
    WorkoutTargetHeader(workoutManager: manager, workout: workout)
        .padding()
}

#Preview("Laps History") {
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
    let _ = {
        for _ in 0..<3 {
            manager.lapManager.startNewLap(type: .work)
        }
        return true
    }()
    
    LapsHistoryView(workoutManager: manager, settings: settings)
}

#Preview("Sensor Set Card") {
    let settings = SettingsManager()
    let recorder = SessionRecorder(settings: settings)
    let peripheral = SimulatedPeripheral(name: "Generic Sensor", settings: settings)
    
    SensorSetCard(
        title: "PRIMARY RECORDER (A)",
        subtitle: "Used for primary display & stats",
        color: .blue,
        recorder: recorder,
        hrSensors: [HeartRateSensor(peripheral: peripheral)].compactMap { $0 },
        pwrSensors: [PowerSensor(peripheral: peripheral)].compactMap { $0 },
        cadSensors: []
    )
    .padding()
}

struct WorkoutPlayerContentView: View {
    @Bindable var viewModel: WorkoutPlayerViewModel
    var profileRepository: ActivityProfileRepository? = nil
    var onNavigateToDevices: (() -> Void)? = nil
    @State private var summaryRecorderSelection: Int = 0
    @State private var showingProfileManager: Bool = false
    
    private var resolvedProfileRepository: ActivityProfileRepository {
        profileRepository ?? .shared
    }
    
    private var connectedPeripheralIDs: [UUID] {
        viewModel.bluetoothManager.peripherals
            .filter(\.isConnected)
            .map(\.id)
    }
    
    var body: some View {
        Group {
            if viewModel.isSummaryState {
                summaryView
            } else if viewModel.workoutManager.isSaving {
                VStack(spacing: 20) {
                    ProgressView()
                        .scaleEffect(1.5)
                    Text("Saving Session Data...")
                        .font(.headline)
                        .foregroundColor(.secondary)
                    Text("Please wait while we generate your TCX and FIT files.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationTitle("Saving...")
            } else if viewModel.isActiveState {
                activeView
            } else {
                setupView
            }
        }
        .onAppear {
            viewModel.applyRememberedAndAutoAssignSensors()
            if let matching = resolvedProfileRepository.profiles.first(where: { $0.id == viewModel.workoutManager.activeProfile.id }) {
                viewModel.workoutManager.activeProfile = matching
            }
        }
        .task {
            await viewModel.workoutManager.checkForPendingRecovery()
        }
        .onChange(of: connectedPeripheralIDs) { oldIDs, newIDs in
            if newIDs.count > oldIDs.count {
                viewModel.allowAutoAssignAgain()
            }
            viewModel.applyRememberedAndAutoAssignSensors()
        }
    }
    
    private var summaryView: some View {
        let hasA = viewModel.workoutManager.recorderA.hasAnySensor
        let hasB = viewModel.workoutManager.recorderB.hasAnySensor
        let bothActive = hasA && hasB
        let selectedRecorder: SessionRecorder = {
            if bothActive {
                return summaryRecorderSelection == 0 ? viewModel.workoutManager.recorderA : viewModel.workoutManager.recorderB
            }
            return hasA ? viewModel.workoutManager.recorderA : viewModel.workoutManager.recorderB
        }()
        
        return ScrollView {
            VStack(spacing: 16) {
                if bothActive {
                    Picker("Summary Set", selection: $summaryRecorderSelection) {
                        Text("Set A").tag(0)
                        Text("Set B").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)
                    .padding(.top, 8)
                }
                
                let summaryDuration = {
                    let lapSum = viewModel.workoutManager.laps.reduce(0.0) { $0 + $1.duration }
                    return lapSum > 0 ? lapSum : viewModel.workoutManager.workoutElapsedTime
                }()
                let summaryWorkKJ = SessionHistoryStore.computeWorkKJ(from: selectedRecorder.trackpoints)
                
                SessionSummaryCard(
                    files: viewModel.workoutManager.exportedFiles,
                    engine: selectedRecorder.engine,
                    durationSeconds: summaryDuration > 0 ? summaryDuration : nil,
                    workKJ: summaryWorkKJ,
                    unitSystem: viewModel.settings.unitSystem,
                    workoutName: viewModel.workoutManager.selectedWorkout?.name ?? "Free Ride"
                )
                    .padding(.horizontal)
                    .accessibilityIdentifier("session_summary_card")
                
                if viewModel.isHealthKitAvailable {
                    VStack(spacing: 6) {
                        Button {
                            Task { await viewModel.saveCurrentSessionToHealthKit() }
                        } label: {
                            if viewModel.isSavingToHealthKit {
                                HStack(spacing: 8) {
                                    ProgressView().controlSize(.small)
                                    Text("Saving to Apple Health...")
                                }
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                            } else if viewModel.healthKitExportResult == .saved {
                                Label("Saved to Apple Health", systemImage: "heart.circle.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                            } else {
                                Label("Save to Apple Health", systemImage: "heart.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                            }
                        }
                        .buttonStyle(.bordered)
                        .tint(viewModel.healthKitExportResult == .saved ? .green : .pink)
                        .disabled(viewModel.isSavingToHealthKit || viewModel.healthKitExportResult == .saved)
                        .padding(.horizontal)
                        .accessibilityIdentifier("save_to_apple_health_button")
                        
                        if case .failed(let message) = viewModel.healthKitExportResult {
                            Text(message)
                                .font(.caption2)
                                .foregroundColor(.red)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal)
                        }
                    }
                }
                
                if viewModel.isIntervalsConfigured,
                   SessionExportFile.preferredGarminFile(from: SessionExportFile.catalog(from: viewModel.workoutManager.exportedFiles)) != nil {
                    let isIntervalsUploaded: Bool = {
                        if case .uploaded = viewModel.intervalsUploadResult { return true }
                        return false
                    }()
                    VStack(spacing: 6) {
                        Button {
                            Task { await viewModel.uploadCurrentSessionToIntervals() }
                        } label: {
                            if viewModel.isUploadingToIntervals {
                                HStack(spacing: 8) {
                                    ProgressView().controlSize(.small)
                                    Text("Uploading to Intervals.icu...")
                                }
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                            } else if isIntervalsUploaded {
                                Label("Uploaded to Intervals.icu", systemImage: "checkmark.icloud.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                            } else {
                                Label("Upload to Intervals.icu", systemImage: "icloud.and.arrow.up")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                            }
                        }
                        .buttonStyle(.bordered)
                        .tint(isIntervalsUploaded ? .green : .purple)
                        .disabled(viewModel.isUploadingToIntervals || isIntervalsUploaded)
                        .padding(.horizontal)
                        .accessibilityIdentifier("upload_to_intervals_button")
                        
                        if case .failed(let message) = viewModel.intervalsUploadResult {
                            Text(message)
                                .font(.caption2)
                                .foregroundColor(.red)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal)
                        }
                    }
                }
                
                if bothActive {
                    Button {
                        viewModel.showingComparison = true
                    } label: {
                        Label("Compare Sensors", systemImage: "chart.bar.xaxis")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.blue)
                    .padding(.horizontal)
                    .accessibilityIdentifier("compare_sensors_button")
                }
                
                // Primary non-destructive Done exit (keeps files saved on disk)
                Button {
                    viewModel.completeSummary()
                } label: {
                    Label("Done (Keep Files)", systemImage: "checkmark.circle.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .padding(.horizontal)
                .accessibilityIdentifier("summary_done_button")
                
                Text("Saved .FIT and .TCX files remain in your app's Documents folder.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                
                Button(role: .destructive) {
                    viewModel.showingDiscardConfirmation = true
                } label: {
                    Label("Discard & Delete Files", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.bordered)
                .padding(.horizontal)
                .accessibilityIdentifier("discard_session_button")
                .alert("Discard Session?", isPresented: $viewModel.showingDiscardConfirmation) {
                    Button("Cancel", role: .cancel) { }
                    Button("Discard", role: .destructive) {
                        viewModel.discardSession()
                    }
                } message: {
                    Text("This will permanently delete the exported .FIT and .TCX files and return to setup.")
                }
            }
            .padding(.vertical)
        }
        .navigationTitle("Session Summary")
        .sheet(isPresented: $viewModel.showingComparison) {
            DualPowerComparisonView(
                recorderA: viewModel.workoutManager.recorderA,
                recorderB: viewModel.workoutManager.recorderB
            )
        }
    }
    
    private var activeView: some View {
        VStack(spacing: 0) {
            // Prominent Standby Banner so riders never mistakenly pedal without recording
            if !viewModel.workoutManager.isRecording {
                standbyBanner
            }
            
            // Status Dashboard (Top)
            if let workout = viewModel.workoutManager.selectedWorkout {
                WorkoutTargetHeader(workoutManager: viewModel.workoutManager, workout: workout)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.secondary.opacity(0.05))
            } else {
                FreeRideHeader(workoutManager: viewModel.workoutManager)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.secondary.opacity(0.05))
            }
            
            Divider()
            
            AdaptiveWorkoutDashboard(
                viewModel: viewModel,
                settings: viewModel.settings,
                profileRepository: resolvedProfileRepository
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            
            // Fixed Bottom Zone (Cockpit & Controls)
            VStack(spacing: 0) {
                Divider()
                
                InteractionCockpit(workoutManager: viewModel.workoutManager) {
                    viewModel.showingStopConfirmation = true
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
            }
            .background(Color.systemBackground)
            .alert("Stop Workout?", isPresented: $viewModel.showingStopConfirmation) {
                Button("Cancel", role: .cancel) { }
                Button("Stop & Save", role: .destructive) {
                    viewModel.workoutManager.stopWorkout()
                }
            } message: {
                Text("This will end the current session and save the data.")
            }
        }
        .navigationTitle(viewModel.workoutManager.selectedWorkout?.name ?? "Free Ride")
        .inlineNavigationBarTitle()
        .toolbar {
            ToolbarItem(placement: .adaptiveTrailing) {
                SensorConnectionStatusBar(
                    recorderA: viewModel.workoutManager.recorderA,
                    recorderB: viewModel.workoutManager.recorderB,
                    trainer: viewModel.workoutManager.trainerController.trainer
                )
            }
        }
    }
    
    private var standbyBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "record.circle")
                .foregroundColor(.orange)
                .font(.headline)
            VStack(alignment: .leading, spacing: 2) {
                Text("STANDBY — NOT RECORDING")
                    .font(.caption.weight(.black))
                    .foregroundColor(.orange)
                Text(viewModel.settings.autoStartOnPedaling ? "Start pedaling or tap Start Recording" : "Tap Start Recording when ready")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button {
                viewModel.workoutManager.startRecording()
                WorkoutFeedback.pauseToggle()
            } label: {
                Text("Record")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
            }
            .buttonStyle(.borderedProminent)
            .tint(.green)
            .accessibilityLabel("Start Recording Now")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.12))
        .accessibilityIdentifier("standby_banner")
    }
    
    private var setupView: some View {
        ScrollView {
            VStack(spacing: 24) {
                if let recovery = viewModel.workoutManager.pendingRecoverySnapshot {
                    recoveryBanner(snapshot: recovery)
                }
                
                if viewModel.availableHRSensors.isEmpty && viewModel.availablePowerSensors.isEmpty && viewModel.availableCadenceSensors.isEmpty {
                    emptySensorsView
                } else {
                    setupContent
                }
            }
            .padding()
        }
        .navigationTitle("New Session")
    }
    
    private func recoveryBanner(snapshot: SessionRecoverySnapshot) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.clockwise.circle.fill")
                    .font(.title3)
                    .foregroundColor(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Interrupted Session Found")
                        .font(.subheadline.weight(.bold))
                    Text("\(snapshot.workoutName) · \(viewModel.formatDuration(snapshot.durationSeconds)) (\(snapshot.totalTrackpoints) samples)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
            }
            
            HStack(spacing: 10) {
                Button {
                    Task { await viewModel.workoutManager.recoverPendingSession() }
                } label: {
                    Label("Recover & Export", systemImage: "square.and.arrow.up")
                        .font(.caption.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .accessibilityIdentifier("recover_session_button")
                
                Button(role: .destructive) {
                    Task { await viewModel.workoutManager.discardPendingRecovery() }
                } label: {
                    Text("Discard")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("discard_recovery_button")
            }
        }
        .padding()
        .background(Color.orange.opacity(0.1))
        .cornerRadius(16)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.orange.opacity(0.3), lineWidth: 1)
        )
        .accessibilityIdentifier("session_recovery_banner")
    }
    
    private var emptySensorsView: some View {
        VStack(spacing: 20) {
            Image(systemName: "sensor.tag.radiowaves.forward")
                .font(.system(size: 60))
                .foregroundColor(.secondary)
            Text("No Connected Sensors")
                .font(.title3.weight(.bold))
            Text("Connect heart rate monitors, power meters, or smart trainers from the Devices tab to start a ride.")
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)
                .padding(.horizontal)
            
            if let onNavigateToDevices {
                Button {
                    onNavigateToDevices()
                } label: {
                    Label("Go to Devices", systemImage: "antenna.radiowaves.left.and.right")
                        .font(.headline)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("empty_sensors_go_to_devices_button")
            }
        }
        .padding(.top, 40)
    }
    
    private var setupContent: some View {
        VStack(spacing: 24) {
            setupHeader
            
            ActivityProfileSelector(
                selectedProfile: $viewModel.workoutManager.activeProfile,
                profiles: resolvedProfileRepository.profiles,
                onCustomize: { showingProfileManager = true }
            )
            .sheet(isPresented: $showingProfileManager) {
                ActivityProfilesManagerView(
                    repository: resolvedProfileRepository,
                    selectedProfile: $viewModel.workoutManager.activeProfile
                )
            }
            
            if let workout = viewModel.workoutManager.selectedWorkout {
                selectedWorkoutCard(workout: workout)
            }

            trainerSelectionCard
            
            sensorSelectionSection
            
            setupControls
        }
    }
    
    private var trainerSelectionCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("CONTROL SOURCE")
                    .font(.caption)
                    .fontWeight(.black)
                    .foregroundColor(.green)
                Text("Device used for ERG and Resistance commands")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            
            Divider()
            
            HStack {
                Label {
                    Text("Smart Trainer").font(.subheadline)
                } icon: {
                    Image(systemName: "cpu").foregroundColor(.green)
                }
                Spacer()
                Picker("Trainer", selection: $viewModel.controlSource) {
                    Text("Read Only (No Control)").tag(nil as ControllableTrainer?)
                    ForEach(viewModel.availableTrainers, id: \.id) { trainer in
                        Text(trainer.name).tag(trainer as ControllableTrainer?)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
            }
        }
        .padding()
        .background(Color.green.opacity(0.05))
        .cornerRadius(16)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.green.opacity(0.2), lineWidth: 1)
        )
    }
    
    private var setupHeader: some View {
        HStack {
            Text("Workout Setup")
                .font(.title2)
                .fontWeight(.bold)
                .accessibilityIdentifier("workout_setup_header")
            Spacer()
            Button("Clear All") {
                viewModel.clearAllSelections()
            }
            .font(.caption)
            .buttonStyle(.bordered)
            .accessibilityIdentifier("clear_all_selections_button")
        }
        .padding(.bottom, 8)
    }
    
    private var sensorSelectionSection: some View {
        VStack(spacing: 24) {
            SensorSetCard(
                title: "PRIMARY RECORDER (A)",
                subtitle: "Used for primary display & stats",
                color: Color.blue,
                recorder: viewModel.recorderA,
                hrSensors: viewModel.availableHRSensors,
                pwrSensors: viewModel.availablePowerSensors,
                cadSensors: viewModel.availableCadenceSensors
            )
            
            SensorSetCard(
                title: "SECONDARY RECORDER (B)",
                subtitle: "Background comparison recording",
                color: Color.purple,
                recorder: viewModel.recorderB,
                hrSensors: viewModel.availableHRSensors,
                pwrSensors: viewModel.availablePowerSensors,
                cadSensors: viewModel.availableCadenceSensors
            )
        }
    }
    
    private func selectedWorkoutCard(workout: StructuredWorkout) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("SELECTED WORKOUT")
                    .font(.caption)
                    .fontWeight(.black)
                    .foregroundColor(.blue)
                Spacer()
                
                Button(action: { viewModel.workoutManager.selectedWorkout = nil }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
            }
            
            Text(workout.name)
                .font(.headline)
            
            WorkoutGraphView(
                workout: workout,
                userFTP: viewModel.settings.userFTP,
                userLTHR: Double(viewModel.settings.userLTHR),
                showAxis: false,
                chartPoints: [],
                scale: viewModel.workoutManager.workoutDifficultyScale
            )
                .frame(height: 60)
                .padding(.vertical, 4)
            
            Text(workout.description)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(2)
        }
        .padding()
        .background(Color.blue.opacity(0.05))
        .cornerRadius(16)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.blue.opacity(0.2), lineWidth: 1)
        )
    }
    
    private var setupControls: some View {
        VStack(spacing: 10) {
            if viewModel.workoutManager.isLoaded {
                Button(action: {
                    viewModel.loadWorkout()
                }) {
                    Label(viewModel.workoutManager.selectedWorkout != nil ? "Reload Workout" : "Reset Free Ride", systemImage: "arrow.down.doc.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                }
                .buttonStyle(.bordered)
                .tint(.blue)
                .accessibilityIdentifier("reload_session_button")
            } else {
                Button(action: {
                    viewModel.loadWorkout()
                }) {
                    Label(viewModel.workoutManager.selectedWorkout != nil ? "Load Workout" : "Start Free Ride", systemImage: viewModel.workoutManager.selectedWorkout != nil ? "arrow.down.doc.fill" : "play.circle.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding()
                }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
                .disabled(!viewModel.hasAnyAssignedSensor)
                .accessibilityIdentifier("start_session_button")
                
                if !viewModel.hasAnyAssignedSensor {
                    Text("Assign at least one sensor to Set A or Set B above to continue.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
        }
        .padding(.top)
    }
}

// MARK: - Components

struct FreeRideHeader: View {
    @Bindable var workoutManager: WorkoutSessionManager
    
    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(formatDuration(workoutManager.workoutElapsedTime))
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("SESSION TIME")
                    .font(.system(size: 10, weight: .black))
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            VStack(alignment: .center, spacing: 2) {
                Text("LAP \(workoutManager.laps.count)")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .accessibilityIdentifier("cockpit_lap_label")
                Text(formatDuration(workoutManager.laps.last?.duration ?? 0))
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            VStack(alignment: .trailing, spacing: 2) {
                if workoutManager.freeRideControlMode == .heartRate {
                    HStack(spacing: 8) {
                        if let commandedWatts = workoutManager.currentTargetPower {
                            VStack(alignment: .trailing, spacing: 0) {
                                Text("\(commandedWatts)")
                                    .font(.system(size: 20, weight: .bold, design: .rounded))
                                    .foregroundColor(.secondary)
                                Text("TARGET W")
                                    .font(.system(size: 8, weight: .black))
                                    .foregroundColor(.secondary)
                            }
                        }
                        VStack(alignment: .trailing, spacing: 0) {
                            Text("\(workoutManager.manualTargetHR)")
                                .font(.system(size: 40, weight: .bold, design: .rounded))
                                .foregroundColor(.red)
                            Text("GOAL BPM")
                                .font(.system(size: 10, weight: .black))
                                .foregroundColor(.secondary)
                            HRControlStatusBadge(status: workoutManager.hrControlStatus)
                        }
                    }
                } else if workoutManager.freeRideControlMode == .power {
                    Text("\(workoutManager.manualTargetPower)")
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                        .foregroundColor(.powerAccent)
                    Text("TARGET W")
                        .font(.caption2.weight(.black))
                        .foregroundColor(.secondary)
                } else {
                    Text("\(Int(workoutManager.resistanceLevel))%")
                        .font(.system(size: 36, weight: .bold, design: .rounded))
                        .foregroundColor(.orange)
                    Text("RESISTANCE")
                        .font(.caption2.weight(.black))
                        .foregroundColor(.secondary)
                }
            }
        }
    }
    
    private func formatDuration(_ interval: TimeInterval) -> String {
        let mins = Int(interval) / 60
        let secs = Int(interval) % 60
        return String(format: "%02d:%02d", mins, secs)
    }
}


