import SwiftUI

struct WorkoutEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var viewModel: WorkoutEditorViewModel
    let settings: SettingsProvider
    var onSaved: ((StructuredWorkout) -> Void)? = nil
    var onDeleted: ((UUID) -> Void)? = nil
    var onOpenSettings: (() -> Void)? = nil
    
    @State private var showingAssistant = false
    @State private var showingDiscardChangesConfirmation = false
    
    init(
        workout: StructuredWorkout?,
        repository: WorkoutRepository = .shared,
        settings: SettingsProvider,
        onSaved: ((StructuredWorkout) -> Void)? = nil,
        onDeleted: ((UUID) -> Void)? = nil,
        onOpenSettings: (() -> Void)? = nil
    ) {
        self._viewModel = State(initialValue: WorkoutEditorViewModel(workout: workout, repository: repository))
        self.settings = settings
        self.onSaved = onSaved
        self.onDeleted = onDeleted
        self.onOpenSettings = onOpenSettings
    }
    
    init(
        viewModel: WorkoutEditorViewModel,
        settings: SettingsProvider,
        onSaved: ((StructuredWorkout) -> Void)? = nil,
        onDeleted: ((UUID) -> Void)? = nil,
        onOpenSettings: (() -> Void)? = nil
    ) {
        self._viewModel = State(initialValue: viewModel)
        self.settings = settings
        self.onSaved = onSaved
        self.onDeleted = onDeleted
        self.onOpenSettings = onOpenSettings
    }
    
    var body: some View {
        @Bindable var vm = viewModel
        
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                // Header (Summary Metrics)
                WorkoutSummaryHeader(
                    duration: vm.totalDuration,
                    tss: vm.tss,
                    intensityFactor: vm.intensityFactor
                )
                .padding()
                .background(Color.secondary.opacity(0.05))
                
                ScrollView {
                    VStack(spacing: 16) {
                        // Collapsible Basic Info
                        CollapsibleWorkoutInfo(
                            name: $vm.name,
                            description: $vm.description,
                            isNewWorkout: vm.isNewWorkout,
                            onDelete: {
                                let deletedID = vm.id
                                vm.deleteWorkout()
                                if let onDeleted {
                                    onDeleted(deletedID)
                                } else {
                                    dismiss()
                                }
                            }
                        )
                        .padding(.horizontal)
                        .padding(.top, 16)
                        
                        // Visual Timeline
                        WorkoutTimelineCanvas(
                            steps: $vm.steps,
                            selectedStepID: $vm.selectedStepID,
                            selectedStepIDs: $vm.selectedStepIDs
                        )
                        .frame(minHeight: 190)
                        .background(Color.black.opacity(0.05))
                        .cornerRadius(12)
                        .padding(.horizontal)
                        
                        // The Horizon Bar (Adaptive Layout)
                        Group {
                            if horizontalSizeClass == .regular {
                                HStack(alignment: .top, spacing: 16) {
                                    StepPalette(viewModel: vm)
                                        .frame(width: 300)
                                    
                                    inspectorSection
                                }
                            } else {
                                VStack(spacing: 16) {
                                    StepPalette(viewModel: vm)
                                    inspectorSection
                                }
                            }
                        }
                        .padding(.horizontal)
                        .padding(.bottom, 32)
                    }
                }
            }
            
            if showingAssistant {
                #if os(macOS)
                assistantSidebar
                #else
                if horizontalSizeClass == .regular {
                    assistantSidebar
                }
                #endif
            }
        }
        .navigationTitle(vm.isNewWorkout ? "New Workout" : "Edit Workout")
        .inlineNavigationBarTitle()
        .navigationBarBackButtonHidden(vm.hasUnsavedChanges)
        .toolbar {
            if vm.hasUnsavedChanges {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Back") {
                        showingDiscardChangesConfirmation = true
                    }
                    .accessibilityLabel("Discard changes and go back")
                }
            }
            
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    vm.undo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .disabled(!vm.canUndo)
                .help("Undo")
                .accessibilityLabel("Undo")
                
                Button {
                    vm.redo()
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                }
                .disabled(!vm.canRedo)
                .help("Redo")
                .accessibilityLabel("Redo")
                
                Button {
                    withAnimation {
                        showingAssistant.toggle()
                        if showingAssistant && vm.assistant == nil {
                            if let key = settings.geminiApiKey, !key.isEmpty {
                                vm.enableAssistant(settings: settings, apiKey: key)
                            }
                        }
                    }
                } label: {
                    Label("Assistant", systemImage: "sparkles")
                        .symbolEffect(.bounce, value: showingAssistant)
                        .foregroundColor(settings.geminiApiKey == nil ? .secondary : .blue)
                }
                .accessibilityLabel("AI Workout Coach")
                .accessibilityIdentifier("editor_assistant_button")
            }
            
            ToolbarItem(placement: .confirmationAction) {
                Button("SAVE") {
                    vm.save()
                    onSaved?(vm.draftWorkout)
                    dismiss()
                }
                .fontWeight(.bold)
                .disabled(!vm.canSave)
                .accessibilityIdentifier("editor_save_button")
            }
        }
        .confirmationDialog(
            "Discard Unsaved Changes?",
            isPresented: $showingDiscardChangesConfirmation,
            titleVisibility: .visible
        ) {
            Button("Discard Changes", role: .destructive) {
                dismiss()
            }
            Button("Keep Editing", role: .cancel) {}
        } message: {
            Text("You have unsaved changes to this workout. Leaving now will discard them.")
        }
        #if !os(macOS)
        .sheet(isPresented: .init(get: { showingAssistant && horizontalSizeClass == .compact }, set: { showingAssistant = $0 })) {
            if let key = settings.geminiApiKey, !key.isEmpty {
                if let coordinator = vm.assistant {
                    AssistantSidebarView(coordinator: coordinator, settings: settings)
                } else {
                    ProgressView()
                        .onAppear {
                            vm.enableAssistant(settings: settings, apiKey: key)
                        }
                }
            } else {
                assistantSetupPlaceholder
            }
        }
        #endif
    }
    
    @ViewBuilder
    private var assistantSidebar: some View {
        Divider()
        if let key = settings.geminiApiKey, !key.isEmpty {
            if let coordinator = viewModel.assistant {
                AssistantSidebarView(coordinator: coordinator, settings: settings)
                    .frame(width: 320)
                    .transition(.move(edge: .trailing))
            } else {
                ProgressView()
                    .frame(width: 320)
                    .onAppear {
                        viewModel.enableAssistant(settings: settings, apiKey: key)
                    }
            }
        } else {
            assistantSetupPlaceholder
                .frame(width: 320)
        }
    }
    
    @ViewBuilder
    private var inspectorSection: some View {
        @Bindable var vm = viewModel
        
        if let firstID = vm.selectedStepIDs.first {
            StepInspector(
                step: Binding<WorkoutStep?>(
                    get: { 
                        vm.steps.first(where: { $0.id == firstID && vm.selectedStepIDs.count == 1 })
                    },
                    set: { newValue in
                        if let newValue = newValue,
                           let index = vm.steps.firstIndex(where: { $0.id == firstID }) {
                            vm.steps[index] = newValue
                        }
                    }
                ),
                selectedIDs: vm.selectedStepIDs,
                onDuplicate: { vm.duplicateStep(id: firstID) },
                onDelete: { vm.deleteStep(id: firstID) },
                onMoveLeft: { vm.moveStepsLeft(ids: [firstID]) },
                onMoveRight: { vm.moveStepsRight(ids: [firstID]) },
                onDuplicateGroup: { vm.duplicateSteps(ids: vm.selectedStepIDs) },
                onDeleteGroup: { vm.deleteSteps(ids: vm.selectedStepIDs) },
                onMoveLeftGroup: { vm.moveStepsLeft(ids: vm.selectedStepIDs) },
                onMoveRightGroup: { vm.moveStepsRight(ids: vm.selectedStepIDs) }
            )
        } else {
            VStack {
                Text("Select a step or tap palette to add")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 100)
            .background(Color.secondary.opacity(0.05))
            .cornerRadius(12)
        }
    }

    private var assistantSetupPlaceholder: some View {
        VStack(spacing: 20) {
            Image(systemName: "sparkles")
                .font(.system(size: 48))
                .foregroundColor(.secondary)
            Text("AI Workout Coach")
                .font(.headline)
            Text("To use the AI Coach, please enter your Gemini API Key in the Settings tab.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
            
            if let onOpenSettings {
                Button {
                    showingAssistant = false
                    onOpenSettings()
                } label: {
                    Label("Open Settings", systemImage: "gear")
                        .font(.headline)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding()
    }
}

struct WorkoutSummaryHeader: View {
    let duration: TimeInterval
    let tss: Double
    let intensityFactor: Double
    
    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(formatDuration(duration))
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("TOTAL TIME")
                    .font(.system(size: 8, weight: .black))
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            VStack(alignment: .center, spacing: 2) {
                Text(String(format: "%.0f", tss))
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                Text("EST. TSS")
                    .font(.system(size: 8, weight: .black))
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            VStack(alignment: .trailing, spacing: 2) {
                Text(String(format: "%.2f", intensityFactor))
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                Text("IF")
                    .font(.system(size: 8, weight: .black))
                    .foregroundColor(.secondary)
            }
        }
    }
    
    private func formatDuration(_ interval: TimeInterval) -> String {
        let hrs = Int(interval) / 3600
        let mins = (Int(interval) % 3600) / 60
        let secs = Int(interval) % 60
        
        if hrs > 0 {
            return String(format: "%02d:%02d:%02d", hrs, mins, secs)
        } else {
            return String(format: "%02d:%02d", mins, secs)
        }
    }
}

#Preview {
    WorkoutEditorView(viewModel: WorkoutEditorViewModel(), settings: SettingsManager())
}
