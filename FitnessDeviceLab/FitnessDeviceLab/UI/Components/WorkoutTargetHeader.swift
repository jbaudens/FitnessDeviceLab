import SwiftUI

struct WorkoutTargetHeader: View {
    @Bindable var workoutManager: WorkoutSessionManager
    let workout: StructuredWorkout
    
    private let timeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.timeStyle = .medium
        return df
    }()
    
    var body: some View {
        VStack(spacing: 8) {
            HStack(alignment: .center) {
                // Time in Interval
                if let step = workoutManager.currentWorkoutStep {
                    let isFinished = workoutManager.isRecording && workout.totalDuration > 0 && workoutManager.workoutElapsedTime >= workout.totalDuration
                    
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .lastTextBaseline, spacing: 4) {
                            let remainingTime = max(0, step.duration - workoutManager.timeInStep)
                            let isCountdown = remainingTime > 0 && remainingTime <= 5.0 && !isFinished
                            
                            Text(isFinished ? "0:00" : formatDuration(remainingTime))
                                .font(.system(size: 32, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(isCountdown ? .orange : .primary)
                                .scaleEffect(isCountdown ? 1.1 : 1.0)
                                .animation(.spring(), value: isCountdown)
                            
                            VStack(alignment: .leading, spacing: 0) {
                                Text("LAP \(max(1, workoutManager.laps.count))")
                                    .font(.system(size: 8, weight: .black))
                                    .foregroundColor(.blue)
                                Text(formatDuration(workoutManager.laps.last?.duration ?? 0))
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundColor(.secondary)
                            }
                        }
                        Text("REMAINING IN STEP")
                            .font(.system(size: 8, weight: .black))
                            .foregroundColor(.secondary)
                    }
                    
                    Spacer()
                    
                    // Session Progress in Middle (Streamlined)
                    VStack(spacing: 2) {
                        Text("\(formatDuration(workoutManager.workoutElapsedTime)) / \(formatDuration(workout.totalDuration))")
                            .font(.system(size: 12, weight: .black, design: .monospaced))
                            .foregroundColor(.primary)
                        
                        let progress = workout.totalDuration > 0
                            ? min(1.0, max(0.0, workoutManager.workoutElapsedTime / workout.totalDuration))
                            : 0.0
                        ProgressView(value: progress)
                            .tint(.blue)
                            .frame(width: 100)
                            .scaleEffect(x: 1, y: 0.5)
                        
                        let remaining = workout.totalDuration - workoutManager.workoutElapsedTime
                        let estimatedEnd = Date().addingTimeInterval(remaining)
                        Text("ETA: \(timeFormatter.string(from: estimatedEnd))")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundColor(.secondary)
                    }
                    
                    Spacer()
                    
                    // Target Power / HR
                    let displayTargetHR = workoutManager.currentTargetHR ?? step.targetHeartRatePercent.map {
                        Int(round($0 * workoutManager.workoutDifficultyScale * Double(workoutManager.settings.userLTHR)))
                    }
                    let displayTargetPower = workoutManager.currentTargetPower ?? (
                        step.targetHeartRatePercent == nil
                            ? step.powerAt(time: workoutManager.timeInStep).map { Int(round($0 * workoutManager.workoutDifficultyScale * workoutManager.settings.userFTP)) }
                            : nil
                    )
                    
                    HStack(spacing: 16) {
                        if let targetHR = displayTargetHR {
                            VStack(alignment: .trailing, spacing: 0) {
                                let scale = workoutManager.workoutDifficultyScale
                                let currentIntensity = (workoutManager.currentWorkoutStep?.targetHeartRatePercent ?? 0) * scale

                                Text("\(targetHR)")
                                    .font(.system(size: 32, weight: .bold, design: .rounded))
                                    .foregroundColor(WorkoutZone.forHRIntensity(currentIntensity).color)
                                Text("GOAL BPM")
                                    .font(.system(size: 8, weight: .black))
                                    .foregroundColor(.secondary)
                            }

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
                        } else if let targetWatts = displayTargetPower {
                            VStack(alignment: .trailing, spacing: 0) {
                                let scale = workoutManager.workoutDifficultyScale
                                let currentIntensity = (workoutManager.currentWorkoutStep?.powerAt(time: workoutManager.timeInStep) ?? 0) * scale

                                Text("\(targetWatts)")
                                    .font(.system(size: 32, weight: .bold, design: .rounded))
                                    .foregroundColor(WorkoutZone.forIntensity(currentIntensity).color)
                                Text("TARGET WATTS")
                                    .font(.system(size: 8, weight: .black))
                                    .foregroundColor(.secondary)
                            }
                        } else {
                            VStack(alignment: .trailing, spacing: 0) {
                                Text("0")
                                    .font(.system(size: 32, weight: .bold, design: .rounded))
                                    .foregroundColor(.secondary)
                                Text("FINISHED")
                                    .font(.system(size: 8, weight: .black))
                                    .foregroundColor(.secondary)
                            }
                        }
                    }

                }
            }
            
            if workoutManager.currentStepIndex < workout.steps.count - 1 {
                let nextStep = workout.steps[workoutManager.currentStepIndex + 1]
                let scale = workoutManager.workoutDifficultyScale
                let nextDurationText = formatStepDuration(nextStep.duration)
                
                HStack {
                    Spacer()
                    if let hrPct = nextStep.targetHeartRatePercent {
                        let nextHR = Int(round(hrPct * scale * Double(workoutManager.settings.userLTHR)))
                        Text("Next: \(nextHR)bpm (\(Int(round(hrPct * scale * 100)))%) for \(nextDurationText)")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundColor(.secondary)
                    } else {
                        let nextWatts = Int(round((nextStep.targetPowerPercent ?? 0.0) * scale * workoutManager.settings.userFTP))
                        Text("Next: \(nextWatts)W (\(Int(round((nextStep.targetPowerPercent ?? 0.0) * scale * 100)))%) for \(nextDurationText)")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
    }
    
    func formatDuration(_ interval: TimeInterval) -> String {
        let clamped = max(0, Int(interval))
        let mins = clamped / 60
        let secs = clamped % 60
        return String(format: "%02d:%02d", mins, secs)
    }
    
    func formatStepDuration(_ interval: TimeInterval) -> String {
        let totalSeconds = max(0, Int(round(interval)))
        let mins = totalSeconds / 60
        let secs = totalSeconds % 60
        if mins == 0 {
            return "\(secs)s"
        } else if secs == 0 {
            return "\(mins)m"
        } else {
            return "\(mins)m \(secs)s"
        }
    }
}
