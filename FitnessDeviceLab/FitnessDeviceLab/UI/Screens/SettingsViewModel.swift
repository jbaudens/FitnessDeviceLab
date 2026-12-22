import Foundation
import Observation

/// Live status of the Intervals.icu credential test in Settings.
public nonisolated enum IntervalsConnectionStatus: Equatable, Sendable {
    case idle
    case testing
    case connected(athleteName: String)
    case failed(String)
}

@Observable
public class SettingsViewModel {
    public let settings: SettingsManager
    public var useAltitudeOverride: Bool = false
    public var intervalsConnectionStatus: IntervalsConnectionStatus = .idle
    
    private let intervalsClient: any IntervalsICUClientProtocol
    
    public init(
        settings: SettingsManager,
        intervalsClient: (any IntervalsICUClientProtocol)? = nil
    ) {
        self.settings = settings
        self.intervalsClient = intervalsClient ?? IntervalsICUService.shared
        self.useAltitudeOverride = settings.altitudeOverride != nil
    }
    
    public func updateAltitudeOverrideToggle(_ isOn: Bool) {
        if !isOn {
            settings.setAltitudeOverride(nil)
        } else {
            settings.setAltitudeOverride(settings.altitudeOverride ?? 0)
        }
    }
    
    /// Verifies the stored Intervals.icu API key & athlete ID against the live API.
    public func testIntervalsConnection() async {
        guard let apiKey = settings.intervalsApiKey?.trimmingCharacters(in: .whitespacesAndNewlines),
              !apiKey.isEmpty else {
            intervalsConnectionStatus = .failed(IntervalsICUError.notConfigured.localizedDescription)
            return
        }
        intervalsConnectionStatus = .testing
        do {
            let profile = try await intervalsClient.testConnection(
                apiKey: apiKey,
                athleteID: settings.intervalsAthleteID
            )
            intervalsConnectionStatus = .connected(athleteName: profile.name)
        } catch {
            intervalsConnectionStatus = .failed(error.localizedDescription)
        }
    }
    
    public func resetToDefaults() {
        settings.setUserFTP(250)
        settings.setUserWeight(75)
        settings.setMaxHR(190)
        settings.setUserLTHR(170)
        settings.setFTPAltitude(0)
        settings.setAltitudeOverride(nil)
        settings.setGeminiApiKey(nil)
        settings.setIntervalsApiKey(nil)
        settings.setIntervalsAthleteID("0")
        settings.setUnitSystem(.metric)
        settings.setAudioCuesEnabled(true)
        settings.setAutoStartOnPedaling(false)
        settings.setScaleErgToAltitude(false)
        settings.setPowerMatchEnabled(false)
        useAltitudeOverride = false
        intervalsConnectionStatus = .idle
    }
}
