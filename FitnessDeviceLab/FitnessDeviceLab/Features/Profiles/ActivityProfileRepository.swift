import Foundation
import Observation

/// Persists customizable `ActivityProfile` configurations atomically in Application Support (`profiles.json`).
@Observable
@MainActor
public final class ActivityProfileRepository {
    public static let shared = ActivityProfileRepository()
    
    private let fileURL: URL?
    private(set) public var profiles: [ActivityProfile] = []
    
    private nonisolated static func defaultStorageURL() -> URL? {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return appSupport
            .appendingPathComponent("FitnessDeviceLab", isDirectory: true)
            .appendingPathComponent("profiles.json")
    }
    
    private init(fileURL: URL? = ActivityProfileRepository.defaultStorageURL()) {
        self.fileURL = fileURL
        loadProfiles()
    }
    
    /// Isolated file-backed factory for unit and UI tests.
    internal static func createForTesting(fileURL: URL) -> ActivityProfileRepository {
        ActivityProfileRepository(fileURL: fileURL)
    }
    
    // MARK: - CRUD Operations
    
    public func add(_ profile: ActivityProfile) {
        profiles.append(profile)
        saveProfiles()
    }
    
    public func update(_ profile: ActivityProfile) {
        if let index = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[index] = profile
        } else {
            profiles.append(profile)
        }
        saveProfiles()
    }
    
    @discardableResult
    public func duplicate(_ profile: ActivityProfile) -> ActivityProfile {
        let clonedPages = profile.pages.map { page in
            DataPage(id: UUID(), title: page.title, fields: page.fields)
        }
        let copy = ActivityProfile(
            id: UUID(),
            name: "\(profile.name) (Copy)",
            iconName: profile.iconName,
            colorName: profile.colorName,
            pinnedMetrics: profile.pinnedMetrics,
            rideAnalyticsFields: profile.rideAnalyticsFields,
            lapAnalyticsFields: profile.lapAnalyticsFields,
            pages: clonedPages,
            graphs: profile.graphs
        )
        add(copy)
        return copy
    }
    
    /// Deletes a profile if at least one other profile remains.
    @discardableResult
    public func delete(_ profile: ActivityProfile) -> Bool {
        guard profiles.count > 1 else { return false }
        let beforeCount = profiles.count
        profiles.removeAll { $0.id == profile.id }
        guard profiles.count != beforeCount else { return false }
        saveProfiles()
        return true
    }
    
    /// Restores the built-in Cycling and DFA Analysis profiles.
    public func resetToDefaults() {
        profiles = ActivityProfile.availableProfiles
        saveProfiles()
    }
    
    // MARK: - Persistence
    
    private func loadProfiles() {
        guard let fileURL, FileManager.default.fileExists(atPath: fileURL.path) else {
            profiles = ActivityProfile.availableProfiles
            saveProfiles()
            return
        }
        
        do {
            let data = try Data(contentsOf: fileURL)
            let decoded = try JSONDecoder().decode([ActivityProfile].self, from: data)
            if decoded.isEmpty {
                profiles = ActivityProfile.availableProfiles
                saveProfiles()
            } else {
                profiles = decoded
            }
        } catch {
            profiles = ActivityProfile.availableProfiles
            saveProfiles()
        }
    }
    
    private func saveProfiles() {
        guard let fileURL else { return }
        do {
            let directory = fileURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let encoded = try encoder.encode(profiles)
            try encoded.write(to: fileURL, options: .atomic)
        } catch {
            print("Error writing activity profiles: \(error)")
        }
    }
}
