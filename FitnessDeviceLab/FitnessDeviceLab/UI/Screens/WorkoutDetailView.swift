import SwiftUI

struct WorkoutDetailView: View {
    let workoutID: UUID
    @Bindable var repository: WorkoutRepository
    let userFTP: Double
    let userLTHR: Double
    let onSelect: (StructuredWorkout) -> Void
    var onEdit: (() -> Void)? = nil
    @Environment(\.dismiss) var dismiss
    
    private var workout: StructuredWorkout? {
        repository.allWorkouts.first(where: { $0.id == workoutID })
    }
    
    var body: some View {
        Group {
            if let workout = workout {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        // Large Graph
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Workout Profile")
                                        .font(.subheadline)
                                        .fontWeight(.bold)
                                        .foregroundColor(.secondary)
                                    
                                    HStack(spacing: 8) {
                                        if workout.isHybrid {
                                            Label("Power", systemImage: "bolt.fill")
                                                .font(.caption)
                                                .fontWeight(.black)
                                                .foregroundColor(.powerAccent)
                                            
                                            Label("Heart Rate", systemImage: "heart.fill")
                                                .font(.caption)
                                                .fontWeight(.black)
                                                .foregroundColor(.red)
                                        } else {
                                            Label(workout.primaryMetric.rawValue, systemImage: workout.primaryMetric == .power ? "bolt.fill" : "heart.fill")
                                                .font(.caption)
                                                .fontWeight(.black)
                                                .foregroundColor(workout.primaryMetric == .power ? .powerAccent : .red)
                                        }
                                    }
                                }
                                
                                Spacer()
                                
                                Text("Z\(workout.primaryZone.rawValue)")
                                    .font(.system(size: 14, weight: .black))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(workout.primaryZone.color)
                                    .foregroundColor(.white)
                                    .cornerRadius(6)
                            }
                            
                            WorkoutGraphView(workout: workout, userFTP: userFTP, userLTHR: userLTHR, chartPoints: [])
                                .frame(height: 200)
                                .padding()
                                .background(Color.secondary.opacity(0.05))
                                .cornerRadius(12)
                        }
                        
                        // Stats
                        HStack(spacing: 20) {
                            statColumn(title: "Duration", value: "\(Int(workout.totalDuration / 60)) min")
                            Spacer()
                            statColumn(title: "Est. TSS", value: "\(Int(round(workout.tss)))")
                            Spacer()
                            statColumn(title: "Intensity", value: "\(String(format: "%.2f", workout.intensityFactor)) IF")
                            Spacer()
                            statColumn(title: "Intervals", value: "\(workout.steps.filter { $0.type == .work }.count)")
                        }
                        .padding()
                        .background(Color.secondary.opacity(0.06))
                        .cornerRadius(12)
                        
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Description")
                                .font(.subheadline)
                                .fontWeight(.bold)
                                .foregroundColor(.secondary)
                            Text(workout.description)
                                .font(.body)
                        }
                        
                        // Step Breakdown
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Workout Steps (\(workout.steps.count))")
                                .font(.subheadline)
                                .fontWeight(.bold)
                                .foregroundColor(.secondary)
                            
                            VStack(spacing: 8) {
                                ForEach(Array(workout.steps.enumerated()), id: \.element.id) { index, step in
                                    stepBreakdownRow(index: index, step: step)
                                }
                            }
                        }
                        
                        VStack(spacing: 12) {
                            Button(action: {
                                onSelect(workout)
                                dismiss()
                            }) {
                                Label("Select Workout", systemImage: "checkmark.circle.fill")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(workout.primaryZone.color)
                            
                            if let onEdit = onEdit {
                                Button(action: {
                                    onEdit()
                                }) {
                                    Label("Edit Workout", systemImage: "pencil")
                                        .font(.headline)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 12)
                                }
                                .buttonStyle(.bordered)
                                .tint(.primary)
                            }
                        }
                    }
                    .padding()
                }
                .navigationTitle(workout.name)
                .toolbar {
                    ToolbarItem(placement: .automatic) {
                        Menu {
                            ShareLink(
                                item: ExportedWorkoutDocument(workout: workout, format: .zwo),
                                preview: SharePreview(WorkoutFileCodec.sanitizedFilename(for: workout.name, extension: "zwo"))
                            ) {
                                Label("Export as Zwift (.zwo)", systemImage: "doc.text")
                            }
                            
                            ShareLink(
                                item: ExportedWorkoutDocument(workout: workout, format: .mrc),
                                preview: SharePreview(WorkoutFileCodec.sanitizedFilename(for: workout.name, extension: "mrc"))
                            ) {
                                Label("Export as MRC (.mrc)", systemImage: "doc.plaintext")
                            }
                        } label: {
                            Label("Export", systemImage: "square.and.arrow.up")
                        }
                        .accessibilityIdentifier("export_workout_menu")
                    }
                }
            } else {
                ContentUnavailableView("Workout Not Found", systemImage: "xmark.circle")
            }
        }
    }
    
    private func statColumn(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
            Text(value)
                .font(.headline)
                .monospacedDigit()
        }
    }
    
    private func stepBreakdownRow(index: Int, step: WorkoutStep) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(step.currentZone.color)
                .frame(width: 10, height: 10)
            
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("\(index + 1). \(step.type.rawValue)")
                        .font(.subheadline.weight(.semibold))
                    if let cadence = step.targetCadence {
                        Text("• \(cadence) rpm")
                            .font(.caption)
                            .foregroundColor(.blue)
                    }
                }
                Text(formatStepTarget(step))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            Text(formatStepDuration(step.duration))
                .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                .foregroundColor(.primary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(10)
    }
    
    private func formatStepTarget(_ step: WorkoutStep) -> String {
        if let hr = step.targetHeartRatePercent {
            let bpm = Int(round(hr * userLTHR))
            return "\(bpm) bpm (\(Int(round(hr * 100)))% LTHR)"
        }
        if let start = step.targetPowerPercent {
            let startW = Int(round(start * userFTP))
            if step.isRamp, let end = step.endTargetPowerPercent {
                let endW = Int(round(end * userFTP))
                return "Ramp \(startW)–\(endW)W (\(Int(round(start * 100)))–\(Int(round(end * 100)))% FTP)"
            }
            return "\(startW)W (\(Int(round(start * 100)))% FTP)"
        }
        return "Free Effort"
    }
    
    private func formatStepDuration(_ duration: TimeInterval) -> String {
        let total = max(0, Int(round(duration)))
        let mins = total / 60
        let secs = total % 60
        if mins == 0 { return "\(secs)s" }
        if secs == 0 { return "\(mins)m" }
        return "\(mins)m \(secs)s"
    }
}

#Preview {
    let workout = StructuredWorkout(
        name: "Endurance Base",
        description: "A steady ride in Zone 2 to build aerobic capacity and fat metabolism.",
        steps: [
            WorkoutStep(duration: 600, targetPowerPercent: 0.5),
            WorkoutStep(duration: 1800, targetPowerPercent: 0.7),
            WorkoutStep(duration: 600, targetPowerPercent: 0.5)
        ]
    )
    
    NavigationStack {
        WorkoutDetailView(workoutID: workout.id, repository: WorkoutRepository.shared, userFTP: 250, userLTHR: 170, onSelect: { _ in })
    }
}
