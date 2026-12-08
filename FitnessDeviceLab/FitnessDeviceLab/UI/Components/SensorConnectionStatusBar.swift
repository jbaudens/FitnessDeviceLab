import SwiftUI

struct SensorConnectionStatusBar: View {
    let recorderA: SessionRecorder
    let recorderB: SessionRecorder
    let trainer: ControllableTrainer?
    
    var body: some View {
        HStack(spacing: 16) {
            let hrSensors = [recorderA.hrSource, recorderB.hrSource].compactMap { $0 }
            if !hrSensors.isEmpty {
                statusIcon(systemName: "heart.fill", isConnected: hrSensors.allSatisfy(\.isConnected), color: .red)
            }
            
            let pwrSensors = [recorderA.powerSource, recorderB.powerSource].compactMap { $0 }
            if !pwrSensors.isEmpty {
                statusIcon(systemName: "bolt.fill", isConnected: pwrSensors.allSatisfy(\.isConnected), color: .orange)
            }
            
            let cadSensors = [recorderA.cadenceSource, recorderB.cadenceSource].compactMap { $0 }
            if !cadSensors.isEmpty {
                statusIcon(systemName: "bicycle", isConnected: cadSensors.allSatisfy(\.isConnected), color: .blue)
            }
            
            if let trainer = trainer {
                statusIcon(systemName: "dial.low.fill", isConnected: trainer.isConnected, color: .purple)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 4)
        .background(Color.secondary.opacity(0.1))
        .cornerRadius(8)
    }
    
    @ViewBuilder
    private func statusIcon(systemName: String, isConnected: Bool, color: Color) -> some View {
        Image(systemName: systemName)
            .foregroundColor(isConnected ? color : .gray.opacity(0.5))
            .opacity(isConnected ? 1.0 : 0.5)
            .overlay(
                Group {
                    if !isConnected {
                        Image(systemName: "line.diagonal")
                            .foregroundColor(.red)
                    }
                }
            )
            .font(.caption)
    }
}
