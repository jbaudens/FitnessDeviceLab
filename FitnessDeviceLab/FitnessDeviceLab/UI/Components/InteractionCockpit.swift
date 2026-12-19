import SwiftUI

/// Bottom workout control bar hosting trainer mode selection, target adjustments, step navigation, and session actions.
///
/// Uses `ViewThatFits` so wide iPad/macOS layouts render on a single untruncated row while narrower panes and iPhones
/// cleanly fall back to a stacked layout without clipping the mode buttons.
struct InteractionCockpit: View {
    @Bindable var workoutManager: WorkoutSessionManager
    var onStop: (() -> Void)? = nil
    
    var body: some View {
        ViewThatFits(in: .horizontal) {
            singleRowLayout(expandedModeLabels: true)
            singleRowLayout(expandedModeLabels: false)
            stackedLayout
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.secondary.opacity(0.1))
                #if os(macOS)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.primary.opacity(0.1), lineWidth: 0.5)
                )
                #endif
        )
        #if os(macOS)
        .padding(.bottom, 8)
        #endif
    }
    
    // MARK: - Responsive Layouts
    
    private func singleRowLayout(expandedModeLabels: Bool) -> some View {
        HStack(spacing: 14) {
            modePicker(expanded: expandedModeLabels, fillWidth: false)
                .fixedSize(horizontal: true, vertical: false)
            
            Divider().frame(height: 36)
            
            adjustmentGroup
                .fixedSize(horizontal: true, vertical: false)
            
            if workoutManager.selectedWorkout != nil {
                Divider().frame(height: 36)
                stepNavigationControls
                    .fixedSize(horizontal: true, vertical: false)
            }
            
            Spacer(minLength: 8)
            
            Divider().frame(height: 36)
            
            sessionControls(isWide: true)
                .fixedSize(horizontal: true, vertical: false)
        }
        .frame(maxWidth: .infinity)
    }
    
    private var stackedLayout: some View {
        VStack(spacing: 10) {
            if workoutManager.selectedWorkout != nil {
                HStack(spacing: 8) {
                    modePicker(expanded: false, fillWidth: true)
                        .frame(maxWidth: 200)
                    Spacer(minLength: 4)
                    stepNavigationControls
                }
            } else {
                modePicker(expanded: false, fillWidth: true)
                    .frame(maxWidth: 420)
            }
            
            adjustmentGroup
            
            Divider()
            
            sessionControls(isWide: false)
        }
        .frame(maxWidth: .infinity)
    }
    
    // MARK: - Mode Picker
    
    @ViewBuilder
    private func modePicker(expanded: Bool, fillWidth: Bool) -> some View {
        if workoutManager.selectedWorkout == nil {
            let options = FreeRideControlMode.allCases.map { mode in
                CockpitModeSegmentOption(
                    id: mode.rawValue,
                    label: expanded ? mode.cockpitFullLabel : mode.cockpitCompactLabel,
                    systemImage: mode.cockpitIcon,
                    accent: mode.cockpitAccent,
                    accessibilityLabel: mode.cockpitAccessibilityLabel,
                    accessibilityIdentifier: mode.cockpitIdentifier
                )
            }
            CockpitModeSegmentBar(
                options: options,
                selectedID: workoutManager.freeRideControlMode.rawValue,
                expanded: expanded,
                fillWidth: fillWidth,
                isDisabled: false
            ) { selectedRaw in
                guard let mode = FreeRideControlMode(rawValue: selectedRaw) else { return }
                workoutManager.freeRideControlMode = mode
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Trainer Control Mode")
        } else {
            let options = [
                CockpitModeSegmentOption(
                    id: "res",
                    label: expanded ? "Resistance" : "RES",
                    systemImage: "dial.medium.fill",
                    accent: .orange,
                    accessibilityLabel: "Resistance mode",
                    accessibilityIdentifier: "cockpit_workout_mode_res"
                ),
                CockpitModeSegmentOption(
                    id: "erg",
                    label: "ERG",
                    systemImage: "bolt.fill",
                    accent: .powerAccent,
                    accessibilityLabel: "ERG mode",
                    accessibilityIdentifier: "cockpit_workout_mode_erg"
                )
            ]
            CockpitModeSegmentBar(
                options: options,
                selectedID: workoutManager.ergModeEnabled ? "erg" : "res",
                expanded: expanded,
                fillWidth: fillWidth,
                isDisabled: !workoutManager.canEnableErgMode
            ) { selectedID in
                workoutManager.ergModeEnabled = (selectedID == "erg")
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Trainer Mode")
        }
    }
    
    // MARK: - Target Adjustments
    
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
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
    }
    
    // MARK: - Step Navigation
    
    private var stepNavigationControls: some View {
        HStack(spacing: 6) {
            Button {
                workoutManager.previousOrRestartStep()
            } label: {
                Image(systemName: "backward.end.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(.primary)
                    .frame(minWidth: 40, minHeight: 38)
                    .background(Color.secondary.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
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
                    .frame(minHeight: 38)
                    .background(Color.blue.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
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
                    .frame(minWidth: 40, minHeight: 38)
                    .background(Color.secondary.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!workoutManager.canSkipStep)
            .opacity(workoutManager.canSkipStep ? 1.0 : 0.4)
            .accessibilityLabel("Skip to Next Step")
            .accessibilityIdentifier("cockpit_skip_step_button")
        }
    }
    
    // MARK: - Session Controls
    
    @ViewBuilder
    private func sessionControls(isWide: Bool) -> some View {
        HStack(spacing: isWide ? 12 : 16) {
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
                
                if !isWide {
                    Spacer(minLength: 8)
                }
                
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
                
                if !isWide {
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
    
    // MARK: - Formatting
    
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

// MARK: - Mode Segment Control

private struct CockpitModeSegmentOption: Identifiable {
    let id: String
    let label: String
    let systemImage: String
    let accent: Color
    let accessibilityLabel: String
    let accessibilityIdentifier: String
}

/// Tactile 44pt segmented pill bar with per-mode accent styling and high-contrast light/dark appearance.
private struct CockpitModeSegmentBar: View {
    let options: [CockpitModeSegmentOption]
    let selectedID: String
    let expanded: Bool
    let fillWidth: Bool
    let isDisabled: Bool
    let onSelect: (String) -> Void
    
    var body: some View {
        HStack(spacing: 4) {
            ForEach(options) { option in
                let isSelected = option.id == selectedID
                Button {
                    guard option.id != selectedID else { return }
                    withAnimation(.snappy(duration: 0.2)) {
                        onSelect(option.id)
                    }
                    WorkoutFeedback.adjustment()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: option.systemImage)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(isSelected ? option.accent : Color.secondary)
                        Text(option.label)
                            .font((expanded ? Font.subheadline : Font.caption).weight(isSelected ? .bold : .semibold))
                            .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .padding(.horizontal, expanded ? 12 : 9)
                    .frame(minWidth: fillWidth ? 0 : 62, maxWidth: fillWidth ? .infinity : nil, minHeight: 38)
                    .background {
                        if isSelected {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(Color.systemBackground)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(option.accent.opacity(0.14))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .stroke(option.accent.opacity(0.55), lineWidth: 1)
                                )
                                .shadow(color: Color.black.opacity(0.08), radius: 2, y: 1)
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.accessibilityLabel)
                .accessibilityIdentifier(option.accessibilityIdentifier)
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.5 : 1.0)
    }
}

extension FreeRideControlMode {
    var cockpitFullLabel: String {
        switch self {
        case .resistance: return "Resistance"
        case .power: return "Power ERG"
        case .heartRate: return "HR ERG"
        }
    }
    
    var cockpitCompactLabel: String {
        switch self {
        case .resistance: return "RES"
        case .power: return "ERG"
        case .heartRate: return "HR ERG"
        }
    }
    
    var cockpitIcon: String {
        switch self {
        case .resistance: return "dial.medium.fill"
        case .power: return "bolt.fill"
        case .heartRate: return "heart.fill"
        }
    }
    
    var cockpitAccent: Color {
        switch self {
        case .resistance: return .orange
        case .power: return .powerAccent
        case .heartRate: return .red
        }
    }
    
    var cockpitAccessibilityLabel: String {
        switch self {
        case .resistance: return "Resistance mode"
        case .power: return "Power ERG mode"
        case .heartRate: return "Heart Rate ERG mode"
        }
    }
    
    var cockpitIdentifier: String {
        switch self {
        case .resistance: return "cockpit_mode_resistance"
        case .power: return "cockpit_mode_power"
        case .heartRate: return "cockpit_mode_heart_rate"
        }
    }
}
