import SwiftUI

struct SensorConnectionStatusBar: View {
    let recorderA: SessionRecorder
    let recorderB: SessionRecorder
    let trainer: ControllableTrainer?
    
    private var hasDisconnectedSensor: Bool {
        let hrDisconnected = [recorderA.hrSource, recorderB.hrSource].compactMap { $0 }.contains { !$0.isConnected }
        let pwrDisconnected = [recorderA.powerSource, recorderB.powerSource].compactMap { $0 }.contains { !$0.isConnected }
        let cadDisconnected = [recorderA.cadenceSource, recorderB.cadenceSource].compactMap { $0 }.contains { !$0.isConnected }
        let trainerDisconnected = trainer.map { !$0.isConnected } ?? false
        return hrDisconnected || pwrDisconnected || cadDisconnected || trainerDisconnected
    }
    
    var body: some View {
        HStack(spacing: 14) {
            let hrSensors = [recorderA.hrSource, recorderB.hrSource].compactMap { $0 }
            if !hrSensors.isEmpty {
                statusIcon(
                    systemName: "heart.fill",
                    label: "Heart Rate Sensor",
                    isConnected: hrSensors.allSatisfy(\.isConnected),
                    color: .red
                )
            }
            
            let pwrSensors = [recorderA.powerSource, recorderB.powerSource].compactMap { $0 }
            if !pwrSensors.isEmpty {
                statusIcon(
                    systemName: "bolt.fill",
                    label: "Power Meter",
                    isConnected: pwrSensors.allSatisfy(\.isConnected),
                    color: .powerAccent
                )
            }
            
            let cadSensors = [recorderA.cadenceSource, recorderB.cadenceSource].compactMap { $0 }
            if !cadSensors.isEmpty {
                statusIcon(
                    systemName: "bicycle",
                    label: "Cadence Sensor",
                    isConnected: cadSensors.allSatisfy(\.isConnected),
                    color: .blue
                )
            }
            
            if let trainer = trainer {
                statusIcon(
                    systemName: "dial.low.fill",
                    label: "Smart Trainer",
                    isConnected: trainer.isConnected,
                    color: .purple
                )
            }
            
            if hasDisconnectedSensor {
                Text("Sensor Disconnected")
                    .font(.caption2.weight(.bold))
                    .foregroundColor(.red)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(hasDisconnectedSensor ? Color.red.opacity(0.12) : Color.secondary.opacity(0.1))
        .cornerRadius(8)
    }
    
    @ViewBuilder
    private func statusIcon(systemName: String, label: String, isConnected: Bool, color: Color) -> some View {
        Image(systemName: systemName)
            .foregroundColor(isConnected ? color : .gray.opacity(0.6))
            .opacity(isConnected ? 1.0 : 0.6)
            .overlay(
                Group {
                    if !isConnected {
                        Image(systemName: "line.diagonal")
                            .foregroundColor(.red)
                    }
                }
            )
            .font(.caption)
            .accessibilityLabel(label)
            .accessibilityValue(isConnected ? "Connected" : "Disconnected")
    }
}
