import Foundation
import Observation

@Observable
@MainActor
public final class HistoryViewModel {
    public let historyStore: SessionHistoryStore
    public let settings: SettingsProvider
    
    public var selectedComparisonArchive: DualTrackpointArchive?
    public var sessionToDelete: RecordedSessionSummary?
    
    public var sessions: [RecordedSessionSummary] {
        historyStore.sessions
    }
    
    public init(historyStore: SessionHistoryStore, settings: SettingsProvider) {
        self.historyStore = historyStore
        self.settings = settings
    }
    
    public func fileURLs(for session: RecordedSessionSummary) -> [URL] {
        historyStore.existingFileURLs(for: session)
    }
    
    public func openComparison(for session: RecordedSessionSummary) {
        selectedComparisonArchive = historyStore.loadDualArchive(for: session)
    }
    
    public func delete(_ session: RecordedSessionSummary) {
        historyStore.delete(session)
        if sessionToDelete?.id == session.id {
            sessionToDelete = nil
        }
    }
    
    public func makeComparisonRecorders(from archive: DualTrackpointArchive) -> (SessionRecorder, SessionRecorder) {
        let recA = SessionRecorder(settings: settings)
        let recB = SessionRecorder(settings: settings)
        recA.trackpoints = archive.pointsA
        recB.trackpoints = archive.pointsB
        return (recA, recB)
    }
    
    public func formatDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(round(seconds)))
        let hrs = total / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        if hrs > 0 {
            return String(format: "%d:%02d:%02d", hrs, mins, secs)
        }
        return String(format: "%02d:%02d", mins, secs)
    }
    
    public func formatDistance(_ meters: Double?) -> String {
        guard let meters else { return "--" }
        let formatted = DataFieldType.distance.format(meters, unitSystem: settings.unitSystem)
        return "\(formatted) \(DataFieldType.distance.unit(for: settings.unitSystem))"
    }
}
