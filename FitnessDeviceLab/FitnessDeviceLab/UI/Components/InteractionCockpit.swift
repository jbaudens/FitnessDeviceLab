import SwiftUI

struct InteractionCockpit: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Bindable var workoutManager: WorkoutSessionManager
    var onStop: (() -> Void)? = nil
    
    private var isRegular: Bool { horizontalSizeClass == .regular }
    
    var body: some View {
        Group {
            if isRegular {
                HStack(spacing: 16) {
                    // 1. Mode Selection
                    modePicker
                    
                    Divider().frame(height: 36)
                    
                    // 2. Incremental Adjustments
                    adjustmentGroup
                    
                    if workoutManager.selectedWorkout != nil {
                        Divider().frame(height: 36)
                        stepNavigationControls
                    }
                    
                    Spacer()
                    
                    Divider().frame(height: 36)
                    
                    // 3. Primary Session Controls
                    sessionControls
                }
            } else {
                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        modePicker
                        if workoutManager.selectedWorkout != nil {
                            Spacer(minLength: 4)
                            stepNavigationControls
                        }
                    }
                    
                    adjustmentGroup
                    
                    Divider()
                    
                    sessionControls
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.secondary.opacity(0.1))
                #if os(macOS)
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(Color.primary.opacity(0.1), lineWidth: 0.5)
                )
                #endif
        )
        #if os(macOS)
        .padding(.bottom, 8)
        #endif
        .foregroundColor(.blue)
    }
    
    @ViewBuilder
    private var modePicker: some View {
        if workoutManager.selectedWorkout == nil {
            Picker("Control Mode", selection: $workoutManager.freeRideControlMode) {
                ForEach(FreeRideControlMode.allCases) { mode in
                    Text(isRegular ? mode.rawValue : mode.shortLabel).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: isRegular ? 260 : .infinity)
            .labelsHidden()
            .accessibilityLabel("Trainer Control Mode")
        } else {
            Picker("Trainer Mode", selection: $workoutManager.ergModeEnabled) {
                Text("RES").tag(false)
                Text("ERG").tag(true)
            }
            .pickerStyle(.segmented)
            .disabled(!workoutManager.canEnableErgMode)
            .frame(maxWidth: isRegular ? 140 : 180)
            .labelsHidden()
            .accessibilityLabel("Trainer Mode")
        }
    }
    
    @ViewBuilder
    private var adjustmentGroup: some View {
        HStack(spacing: 6) {
            let coarseAmount = (workoutManager.selectedWorkout == nil && workoutManager.freeRideControlMode == .power) ? 10 : 5
            
            // Coarse Down
            cockpitStepButton(
                systemImage: "minus.square.fill",
                accessibilityLabel: "Decrease \(currentLabelString.lowercased()) by \(coarseAmount)",
                foreground: .secondary
            ) {
                workoutManager.adjustManualTarget(amount: -coarseAmount)
                WorkoutFeedback.adjustment()
            }
            
            // Fine Down
            cockpitStepButton(
                systemImage: "minus.circle.fill",
                accessibilityLabel: "Decrease \(currentLabelString.lowercased()) by 1",
                foreground: .blue
            ) {
                workoutManager.adjustManualTarget(amount: -1)
                WorkoutFeedback.adjustment()
            }
            
            // Value
            VStack(spacing: 0) {
                Text(currentValueString)
                    .font(.system(.title3, design: .monospaced).weight(.bold))
                    .foregroundColor(.primary)
                Text(currentLabelString)
                    .font(.caption2.weight(.bold))
                    .foregroundColor(.secondary)
            }
            .frame(minWidth: 68)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(currentLabelString) \(currentValueString)")
            
            // Fine Up
            cockpitStepButton(
                systemImage: "plus.circle.fill",
                accessibilityLabel: "Increase \(currentLabelString.lowercased()) by 1",
                foreground: .blue
            ) {
                workoutManager.adjustManualTarget(amount: 1)
                WorkoutFeedback.adjustment()
            }
            
            // Coarse Up
            cockpitStepButton(
                systemImage: "plus.square.fill",
                accessibilityLabel: "Increase \(currentLabelString.lowercased()) by \(coarseAmount)",
                foreground: .secondary
            ) {
                workoutManager.adjustManualTarget(amount: coarseAmount)
                WorkoutFeedback.adjustment()
            }
        }
    }
    
    private func cockpitStepButton(
        systemImage: String,
        accessibilityLabel: String,
        foreground: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundColor(foreground)
                .frame(minWidth: 44, minHeight: 44)
                .background(foreground.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
    
    private var stepNavigationControls: some View {
        HStack(spacing: 6) {
            Button {
                workoutManager.previousOrRestartStep()
            } label: {
                Image(systemName: "backward.end.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(.primary)
                    .frame(minWidth: 40, minHeight: 36)
                    .background(Color.secondary.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!workoutManager.canRestartOrGoPreviousStep)
            .opacity(workoutManager.canRestartOrGoPreviousStep ? 1.0 : 0.4)
            .accessibilityLabel("Previous or Restart Step")
            .accessibilityIdentifier("cockpit_previous_step_button")
            
            Button {
                workoutManager.extendCurrentStep(by: 60)
            } label: {
                Text("+1m")
                    .font(.caption.weight(.black))
                    .monospacedDigit()
                    .foregroundColor(.blue)
                    .padding(.horizontal, 8)
                    .frame(minHeight: 36)
                    .background(Color.blue.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Extend Current Step by 1 Minute")
            .accessibilityIdentifier("cockpit_extend_step_button")
            
            Button {
                workoutManager.skipCurrentStep()
            } label: {
                Image(systemName: "forward.end.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(.primary)
                    .frame(minWidth: 40, minHeight: 36)
                    .background(Color.secondary.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!workoutManager.canSkipStep)
            .opacity(workoutManager.canSkipStep ? 1.0 : 0.4)
            .accessibilityLabel("Skip to Next Step")
            .accessibilityIdentifier("cockpit_skip_step_button")
        }
    }
    
    @ViewBuilder
    private var sessionControls: some View {
        HStack(spacing: 16) {
            if !workoutManager.isRecording {
                // Cancel
                Button(action: {
                    workoutManager.cancelSession()
                }) {
                    circularControl(icon: "xmark", color: .gray, size: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cancel Session")
                .accessibilityIdentifier("cockpit_cancel_button")
                
                Spacer(minLength: 8)
                
                // Start Recording
                Button(action: {
                    workoutManager.startRecording()
                    WorkoutFeedback.pauseToggle()
                }) {
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill")
                        Text("START RECORDING")
                            .font(.subheadline.weight(.black))
                    }
                    .padding(.horizontal, 20)
                    .frame(minHeight: 44)
                    .background(Color.green)
                    .foregroundColor(.white)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Start Recording")
                .accessibilityIdentifier("cockpit_start_recording_button")
            } else {
                // Lap
                Button(action: { workoutManager.manualLap() }) {
                    circularControl(icon: "flag.fill", color: .blue, size: 44)
                }
                .disabled(workoutManager.isPaused)
                .opacity(workoutManager.isPaused ? 0.45 : 1.0)
                .buttonStyle(.plain)
                .accessibilityLabel("Mark Lap")
                .accessibilityHint("Starts a new lap interval")
                .accessibilityIdentifier("cockpit_lap_button")
                
                // Pause/Resume (largest primary control)
                Button(action: {
                    if workoutManager.isPaused {
                        workoutManager.resumeWorkout()
                    } else {
                        workoutManager.pauseWorkout()
                    }
                    WorkoutFeedback.pauseToggle()
                }) {
                    circularControl(
                        icon: workoutManager.isPaused ? "play.fill" : "pause.fill",
                        color: .orange,
                        size: 52
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(workoutManager.isPaused ? "Resume Workout" : "Pause Workout")
                .accessibilityIdentifier("cockpit_pause_resume_button")
                
                if !isRegular {
                    Spacer(minLength: 12)
                } else {
                    Divider().frame(height: 30)
                }
                
                // Stop (deliberately separated from Pause to prevent accidental taps)
                Button(action: { onStop?() }) {
                    circularControl(icon: "stop.fill", color: .red, size: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Stop Workout")
                .accessibilityHint("Ends the session and opens the save summary")
                .accessibilityIdentifier("cockpit_stop_button")
            }
        }
    }
    
    private func circularControl(icon: String, color: Color, size: CGFloat = 44) -> some View {
        Image(systemName: icon)
            .font(.system(size: size * 0.45, weight: .bold))
            .foregroundColor(.white)
            .frame(width: size, height: size)
            .background(color.gradient)
            .clipShape(Circle())
            .shadow(radius: 2)
            .contentShape(Circle())
    }
    
    private var currentValueString: String {
        if workoutManager.selectedWorkout != nil {
            return workoutManager.ergModeEnabled ? "\(Int(round(workoutManager.workoutDifficultyScale * 100)))%" : "\(Int(workoutManager.resistanceLevel))%"
        }
        switch workoutManager.freeRideControlMode {
        case .heartRate: return "\(workoutManager.manualTargetHR)"
        case .power: return "\(workoutManager.manualTargetPower)"
        case .resistance: return "\(Int(workoutManager.resistanceLevel))%"
        }
    }
    
    private var currentLabelString: String {
        if workoutManager.selectedWorkout != nil {
            return workoutManager.ergModeEnabled ? "INTENSITY" : "LEVEL"
        }
        switch workoutManager.freeRideControlMode {
        case .heartRate: return "BPM"
        case .power: return "WATTS"
        case .resistance: return "LEVEL"
        }
    }
}
