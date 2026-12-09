import SwiftUI

struct StepInspector: View {
    @Binding var step: WorkoutStep?
    var selectedIDs: Set<UUID> = []
    var onDuplicate: () -> Void
    var onDelete: () -> Void
    var onMoveLeft: () -> Void = {}
    var onMoveRight: () -> Void = {}
    var onDuplicateGroup: () -> Void = {}
    var onDeleteGroup: () -> Void = {}
    var onMoveLeftGroup: () -> Void = {}
    var onMoveRightGroup: () -> Void = {}
    
    @State private var localStep: WorkoutStep?
    @State private var isRampEnabled: Bool = false
    
    private let durationPresets: [(label: String, seconds: TimeInterval)] = [
        ("30s", 30),
        ("1m", 60),
        ("3m", 180),
        ("5m", 300),
        ("10m", 600),
        ("15m", 900)
    ]
    
    var body: some View {
        VStack(spacing: 0) {
            if selectedIDs.count > 1 {
                GroupActionsView(
                    count: selectedIDs.count,
                    onDuplicate: onDuplicateGroup,
                    onDelete: onDeleteGroup,
                    onMoveLeft: onMoveLeftGroup,
                    onMoveRight: onMoveRightGroup
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if let editingStep = localStep {
                VStack(alignment: .leading, spacing: 16) {
                    // Action Header
                    HStack {
                        Text("EDITING STEP")
                            .font(.caption2.weight(.black))
                            .foregroundColor(.secondary)
                        
                        Spacer()
                        
                        HStack(spacing: 6) {
                            actionIconButton(icon: "arrow.left", label: "Move Step Left", action: onMoveLeft)
                            actionIconButton(icon: "arrow.right", label: "Move Step Right", action: onMoveRight)
                            Divider().frame(height: 20).padding(.horizontal, 2)
                            actionIconButton(icon: "plus.square.on.square", label: "Duplicate Step", action: onDuplicate)
                            actionIconButton(icon: "trash", label: "Delete Step", color: .red, action: onDelete)
                        }
                    }
                    
                    VStack(alignment: .leading, spacing: 16) {
                        // Metric Selection
                        VStack(alignment: .leading, spacing: 6) {
                            Text("TARGET METRIC")
                                .font(.caption2.weight(.black))
                                .foregroundColor(.secondary)
                            
                            Picker("Target Metric", selection: metricBinding) {
                                Label("Power", systemImage: "bolt.fill").tag(StructuredWorkout.WorkoutMetric.power)
                                Label("Heart Rate", systemImage: "heart.fill").tag(StructuredWorkout.WorkoutMetric.heartRate)
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(maxWidth: 240)
                        }

                        // Interval Type Selection
                        VStack(alignment: .leading, spacing: 6) {
                            Text("INTERVAL TYPE")
                                .font(.caption2.weight(.black))
                                .foregroundColor(.secondary)
                            
                            Picker("Interval Type", selection: typeBinding) {
                                ForEach(WorkoutStepType.allCases, id: \.self) { type in
                                    Text(type.rawValue).tag(type)
                                }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            .frame(maxWidth: 340)
                        }

                        // Intensity Control with visible Ramp toggle & fine steppers
                        let isHR = editingStep.targetHeartRatePercent != nil
                        if !isHR {
                            Toggle("Ramp Power", isOn: isRamp)
                                .font(.subheadline.weight(.semibold))
                                .accessibilityIdentifier("inspector_ramp_toggle")
                        }
                        
                        inspectorSlider(
                            title: isRampEnabled && !isHR ? "START INTENSITY" : "INTENSITY",
                            subtitle: isHR ? "% of LTHR" : "% of FTP",
                            value: isHR ? targetHRPct : targetPct,
                            range: isHR ? 0.4...1.2 : 0.1...2.5,
                            step: 0.01,
                            color: editingStep.currentZone.color,
                            formatter: { "\(Int(round($0 * 100)))%" }
                        )
                        
                        // End Intensity (Ramp only, Power only)
                        if isRampEnabled && !isHR {
                            inspectorSlider(
                                title: "END INTENSITY",
                                subtitle: "% of FTP",
                                value: endTargetPct,
                                range: 0.1...2.5,
                                step: 0.01,
                                color: editingStep.currentZone.color,
                                formatter: { "\(Int(round($0 * 100)))%" }
                            )
                        }
                        
                        // Duration Control + quick preset chips
                        VStack(alignment: .leading, spacing: 8) {
                            inspectorSlider(
                                title: "DURATION",
                                value: durationBinding,
                                range: 15...7200,
                                step: 15,
                                color: .blue,
                                formatter: { formatDuration($0) }
                            )
                            
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(durationPresets, id: \.seconds) { preset in
                                        let isCurrent = abs(durationBinding.wrappedValue - preset.seconds) < 0.5
                                        Button {
                                            durationBinding.wrappedValue = preset.seconds
                                        } label: {
                                            Text(preset.label)
                                                .font(.caption.weight(.bold))
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 6)
                                                .frame(minHeight: 34)
                                                .background(isCurrent ? Color.blue : Color.blue.opacity(0.1))
                                                .foregroundColor(isCurrent ? .white : .blue)
                                                .clipShape(Capsule())
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("Set duration to \(preset.label)")
                                    }
                                }
                            }
                        }
                        
                        // Optional Target Cadence Control
                        VStack(alignment: .leading, spacing: 8) {
                            Toggle("Target Cadence", isOn: hasCadenceBinding)
                                .font(.subheadline.weight(.semibold))
                                .accessibilityIdentifier("inspector_cadence_toggle")
                            
                            if editingStep.targetCadence != nil {
                                HStack(spacing: 12) {
                                    stepAdjustButton(icon: "minus", label: "Decrease target cadence by 5 RPM", color: .blue) {
                                        let current = localStep?.targetCadence ?? 90
                                        localStep?.targetCadence = max(40, current - 5)
                                        syncBack()
                                    }
                                    
                                    Text("\(editingStep.targetCadence ?? 90) RPM")
                                        .font(.system(.subheadline, design: .monospaced).weight(.bold))
                                        .frame(minWidth: 84)
                                        .padding(.vertical, 6)
                                        .background(Color.primary.opacity(0.05))
                                        .cornerRadius(6)
                                    
                                    stepAdjustButton(icon: "plus", label: "Increase target cadence by 5 RPM", color: .blue) {
                                        let current = localStep?.targetCadence ?? 90
                                        localStep?.targetCadence = min(140, current + 5)
                                        syncBack()
                                    }
                                    
                                    Spacer()
                                }
                            }
                        }
                    }
                }
                .padding(16)
                .background(Color.secondarySystemGroupedBackground)
                .cornerRadius(12)
                .shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onChange(of: step, initial: true) { oldValue, newValue in
            let didSwitchStep = oldValue?.id != newValue?.id
            localStep = newValue
            if didSwitchStep {
                isRampEnabled = newValue?.isRamp ?? false
            } else if newValue?.isRamp == true {
                isRampEnabled = true
            }
        }
        .animation(.spring(response: 0.3), value: step?.id)
        .animation(.spring(response: 0.3), value: selectedIDs.count)
        .animation(.spring(response: 0.3), value: isRampEnabled)
    }
    
    // MARK: - Components
    
    private func inspectorSlider(
        title: String,
        subtitle: String? = nil,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        color: Color,
        formatter: @escaping (Double) -> String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.caption2.weight(.black))
                        .foregroundColor(.secondary)
                    if let subtitle = subtitle {
                        Text(subtitle)
                            .font(.caption2)
                            .foregroundColor(.secondary.opacity(0.8))
                    }
                }
                Spacer()
                Text(formatter(value.wrappedValue))
                    .font(.system(.subheadline, design: .monospaced).weight(.bold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.06))
                    .cornerRadius(6)
            }
            
            HStack(spacing: 8) {
                stepAdjustButton(icon: "minus", label: "Decrease \(title.lowercased())", color: color) {
                    value.wrappedValue = max(range.lowerBound, value.wrappedValue - step)
                }
                
                Slider(value: value, in: range, step: step)
                    .tint(color)
                    .accessibilityLabel(title)
                    .accessibilityValue(formatter(value.wrappedValue))
                
                stepAdjustButton(icon: "plus", label: "Increase \(title.lowercased())", color: color) {
                    value.wrappedValue = min(range.upperBound, value.wrappedValue + step)
                }
            }
        }
    }
    
    private func stepAdjustButton(icon: String, label: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.subheadline.weight(.bold))
                .foregroundColor(color)
                .frame(minWidth: 44, minHeight: 44)
                .background(color.opacity(0.12))
                .cornerRadius(10)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
    
    private func actionIconButton(icon: String, label: String, color: Color = .blue, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.subheadline.weight(.bold))
                .foregroundColor(color)
                .frame(minWidth: 44, minHeight: 44)
                .background(color.opacity(0.1))
                .cornerRadius(10)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
    
    // MARK: - Helpers
    
    private func formatDuration(_ duration: TimeInterval) -> String {
        let hrs = Int(duration) / 3600
        let mins = (Int(duration) % 3600) / 60
        let secs = Int(duration) % 60
        if hrs > 0 {
            return String(format: "%dh %02dm", hrs, mins)
        } else if mins > 0 {
            return String(format: "%02dm %02ds", mins, secs)
        } else {
            return String(format: "%02ds", secs)
        }
    }
    
    // MARK: - Safe Local Bindings
    
    private var durationBinding: Binding<Double> {
        Binding(
            get: { localStep?.duration ?? 0.0 },
            set: { 
                localStep?.duration = $0
                syncBack()
            }
        )
    }
    
    private var hasCadenceBinding: Binding<Bool> {
        Binding(
            get: { localStep?.targetCadence != nil },
            set: { enabled in
                localStep?.targetCadence = enabled ? (localStep?.targetCadence ?? 90) : nil
                syncBack()
            }
        )
    }
    
    private var targetPct: Binding<Double> {
        Binding(
            get: { min(2.5, max(0.1, localStep?.targetPowerPercent ?? 0.5)) },
            set: { newValue in
                localStep?.targetPowerPercent = newValue
                if !isRampEnabled {
                    localStep?.endTargetPowerPercent = newValue
                }
                syncBack()
            }
        )
    }

    private var targetHRPct: Binding<Double> {
        Binding(
            get: { min(1.2, max(0.4, localStep?.targetHeartRatePercent ?? 0.8)) },
            set: { 
                localStep?.targetHeartRatePercent = $0
                syncBack()
            }
        )
    }

    private var metricBinding: Binding<StructuredWorkout.WorkoutMetric> {
        Binding(
            get: { 
                localStep?.targetHeartRatePercent != nil ? .heartRate : .power 
            },
            set: { newMetric in
                if newMetric == .heartRate {
                    let currentVal = min(1.2, max(0.4, localStep?.targetPowerPercent ?? 0.8))
                    localStep?.targetHeartRatePercent = currentVal
                    localStep?.targetPowerPercent = nil
                    localStep?.endTargetPowerPercent = nil
                    isRampEnabled = false
                } else {
                    let currentVal = min(2.5, max(0.1, localStep?.targetHeartRatePercent ?? 0.7))
                    localStep?.targetPowerPercent = currentVal
                    localStep?.endTargetPowerPercent = currentVal
                    localStep?.targetHeartRatePercent = nil
                    isRampEnabled = false
                }
                syncBack()
            }
        )
    }

    private var typeBinding: Binding<WorkoutStepType> {
        Binding(
            get: { localStep?.type ?? .work },
            set: { 
                localStep?.type = $0
                syncBack()
            }
        )
    }
    
    private var endTargetPct: Binding<Double> {
        Binding(
            get: { min(2.5, max(0.1, localStep?.endTargetPowerPercent ?? localStep?.targetPowerPercent ?? 0.5)) },
            set: { 
                localStep?.endTargetPowerPercent = $0
                syncBack()
            }
        )
    }
    
    private var isRamp: Binding<Bool> {
        Binding(
            get: { isRampEnabled },
            set: { enabled in
                isRampEnabled = enabled
                if !enabled {
                    localStep?.endTargetPowerPercent = localStep?.targetPowerPercent
                } else {
                    let start = localStep?.targetPowerPercent ?? 0.7
                    if abs((localStep?.endTargetPowerPercent ?? start) - start) <= 0.001 {
                        localStep?.endTargetPowerPercent = start >= 2.4 ? max(0.1, start - 0.1) : min(2.5, start + 0.1)
                    }
                }
                syncBack()
            }
        )
    }
    
    private func syncBack() {
        if let local = localStep {
            step = local
        }
    }
}

struct GroupActionsView: View {
    let count: Int
    var onDuplicate: () -> Void
    var onDelete: () -> Void
    var onMoveLeft: () -> Void = {}
    var onMoveRight: () -> Void = {}
    
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("GROUP ACTIONS")
                    .font(.caption2.weight(.black))
                    .foregroundColor(.secondary)
                Text("\(count) selected")
                    .font(.subheadline.weight(.bold))
            }
            
            Spacer()
            
            HStack(spacing: 6) {
                actionIconButton(icon: "arrow.left", label: "Move Selected Steps Left", action: onMoveLeft)
                actionIconButton(icon: "arrow.right", label: "Move Selected Steps Right", action: onMoveRight)
                Divider().frame(height: 20).padding(.horizontal, 2)
                actionIconButton(icon: "plus.square.on.square.fill", label: "Duplicate Selected Steps", action: onDuplicate)
                actionIconButton(icon: "trash.fill", label: "Delete Selected Steps", color: .red, action: onDelete)
            }
        }
        .padding()
        .background(Color.secondarySystemGroupedBackground)
        .cornerRadius(12)
        .shadow(color: Color.black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
    
    private func actionIconButton(icon: String, label: String, color: Color = .blue, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.subheadline.weight(.bold))
                .foregroundColor(color)
                .frame(minWidth: 44, minHeight: 44)
                .background(color.opacity(0.1))
                .cornerRadius(10)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}
