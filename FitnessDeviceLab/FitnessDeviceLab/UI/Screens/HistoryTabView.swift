import SwiftUI

struct HistoryTabView: View {
    @Bindable var viewModel: HistoryViewModel
    
    var body: some View {
        Group {
            if viewModel.sessions.isEmpty {
                ContentUnavailableView(
                    "No Saved Sessions",
                    systemImage: "clock.arrow.circlepath",
                    description: Text("Completed rides will appear here so you can review metrics, re-open Dual Power Lab, or share .FIT and .TCX files anytime.")
                )
            } else {
                List {
                    ForEach(viewModel.sessions) { session in
                        HistorySessionRow(session: session, viewModel: viewModel)
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                }
                .adaptiveListStyle()
                .background(Color.systemGroupedBackground)
            }
        }
        .navigationTitle("History")
        .sheet(isPresented: Binding(
            get: { viewModel.selectedComparisonArchive != nil },
            set: { if !$0 { viewModel.selectedComparisonArchive = nil } }
        )) {
            if let archive = viewModel.selectedComparisonArchive {
                let (recA, recB) = viewModel.makeComparisonRecorders(from: archive)
                DualPowerComparisonView(recorderA: recA, recorderB: recB)
            }
        }
        .confirmationDialog(
            "Delete Session?",
            isPresented: Binding(
                get: { viewModel.sessionToDelete != nil },
                set: { if !$0 { viewModel.sessionToDelete = nil } }
            ),
            titleVisibility: .visible,
            presenting: viewModel.sessionToDelete
        ) { session in
            Button("Delete Session & Files", role: .destructive) {
                viewModel.delete(session)
            }
            Button("Cancel", role: .cancel) {
                viewModel.sessionToDelete = nil
            }
        } message: { session in
            Text("This will permanently remove \"\(session.workoutName)\" and its exported .FIT/.TCX files.")
        }
    }
}

private struct HistorySessionRow: View {
    let session: RecordedSessionSummary
    let viewModel: HistoryViewModel
    
    var body: some View {
        let files = viewModel.fileURLs(for: session)
        let showAltitudeNP: Bool = {
            guard let actual = session.normalizedPower, let sl = session.seaLevelNP else { return false }
            return abs(sl - actual) >= 1.0
        }()
        
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.workoutName)
                        .font(.headline)
                    Text(session.startTime.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                if session.hasDualComparison {
                    Text("DUAL LAB")
                        .font(.caption2.weight(.black))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.purple.opacity(0.15))
                        .foregroundColor(.purple)
                        .cornerRadius(5)
                }
            }
            
            HStack(spacing: 14) {
                compactStat(label: "TIME", value: viewModel.formatDuration(session.durationSeconds), color: .primary)
                compactStat(label: "AVG PWR", value: session.avgPower.map { "\(Int(round($0)))W" } ?? "--", color: .powerAccent)
                compactStat(label: "NP", value: session.normalizedPower.map { "\(Int(round($0)))W" } ?? "--", color: .orange)
                if showAltitudeNP, let slNP = session.seaLevelNP {
                    compactStat(label: "SL NP", value: "\(Int(round(slNP)))W", color: .teal)
                }
                compactStat(label: "AVG HR", value: session.avgHR.map { "\(Int(round($0)))" } ?? "--", color: .red)
                Spacer(minLength: 0)
            }
            
            HStack(spacing: 12) {
                if let tss = session.tss {
                    Text("TSS \(Int(round(tss)))")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.secondary)
                }
                if let kJ = session.workKJ {
                    Text("\(Int(round(kJ))) kJ")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.secondary)
                }
                if session.distanceMeters != nil {
                    Text(viewModel.formatDistance(session.distanceMeters))
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(.secondary)
                }
                Spacer()
            }
            
            Divider()
            
            HStack(spacing: 8) {
                if session.hasDualComparison {
                    Button {
                        viewModel.openComparison(for: session)
                    } label: {
                        Label("Compare", systemImage: "chart.bar.xaxis")
                            .font(.caption.weight(.bold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.blue)
                    .controlSize(.small)
                }
                
                if !files.isEmpty {
                    ShareLink(items: files) {
                        Label("Export", systemImage: "square.and.arrow.up")
                            .font(.caption.weight(.bold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                
                Spacer()
                
                Button(role: .destructive) {
                    viewModel.sessionToDelete = session
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel("Delete \(session.workoutName)")
            }
        }
        .padding()
        .background(Color.secondarySystemGroupedBackground)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.secondary.opacity(0.14), lineWidth: 1)
        )
    }
    
    private func compactStat(label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.caption2.weight(.black))
                .foregroundColor(.secondary)
            Text(value)
                .font(.system(.subheadline, design: .rounded).weight(.bold))
                .monospacedDigit()
                .foregroundColor(color)
        }
    }
}
