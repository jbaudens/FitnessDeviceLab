import Foundation
import Observation

/// A read-only interface for application settings.
public protocol SettingsProvider: AnyObject, Observation.Observable {
    var userFTP: Double { get }
    var maxHR: Int { get }
    var userLTHR: Int { get }
    var altitudeOverride: Double? { get }
    var userWeight: Double { get }
    var ftpAltitude: Double { get }
    var geminiApiKey: String? { get }
    var unitSystem: UnitSystem { get }
    var audioCuesEnabled: Bool { get }
    var autoStartOnPedaling: Bool { get }
    var scaleErgToAltitude: Bool { get }
    var powerMatchEnabled: Bool { get }
    var metricsSettings: MetricsSettings { get }
}

public extension SettingsProvider {
    var scaleErgToAltitude: Bool { false }
    var powerMatchEnabled: Bool { false }
}

@Observable
public class SettingsManager: SettingsProvider {
    private let defaults: UserDefaults
    private let secretStore: any SecretStoring

    public var geminiApiKey: String? {
        didSet {
            if let val = geminiApiKey {
                secretStore.saveString(val, service: "com.fitnessdevicelab.gemini", account: "api_key")
            } else {
                secretStore.delete(service: "com.fitnessdevicelab.gemini", account: "api_key")
            }
        }
    }

    public var userFTP: Double {
        didSet {
            if userFTP < 1.0 {
                userFTP = 1.0
                return
            }
            defaults.set(userFTP, forKey: "userFTP")
        }
    }

    public var maxHR: Int {
        didSet {
            if maxHR < 1 {
                maxHR = 1
                return
            }
            defaults.set(maxHR, forKey: "maxHeartRate")
        }
    }

    public var userLTHR: Int {
        didSet {
            if userLTHR < 1 {
                userLTHR = 1
                return
            }
            defaults.set(userLTHR, forKey: "userLTHR")
        }
    }

    public var altitudeOverride: Double? {
        didSet { 
            if let val = altitudeOverride {
                defaults.set(val, forKey: "altitudeOverride")
            } else {
                defaults.removeObject(forKey: "altitudeOverride")
            }
        }
    }

    public var userWeight: Double {
        didSet {
            if userWeight < 1.0 {
                userWeight = 1.0
                return
            }
            defaults.set(userWeight, forKey: "userWeight")
        }
    }

    public var ftpAltitude: Double {
        didSet {
            if ftpAltitude < 0.0 {
                ftpAltitude = 0.0
                return
            }
            defaults.set(ftpAltitude, forKey: "ftpAltitude")
        }
    }

    public var unitSystem: UnitSystem {
        didSet {
            defaults.set(unitSystem.rawValue, forKey: "unitSystem")
        }
    }

    public var audioCuesEnabled: Bool {
        didSet {
            defaults.set(audioCuesEnabled, forKey: "audioCuesEnabled")
        }
    }

    public var autoStartOnPedaling: Bool {
        didSet {
            defaults.set(autoStartOnPedaling, forKey: "autoStartOnPedaling")
        }
    }

    public var scaleErgToAltitude: Bool {
        didSet {
            defaults.set(scaleErgToAltitude, forKey: "scaleErgToAltitude")
        }
    }

    public var powerMatchEnabled: Bool {
        didSet {
            defaults.set(powerMatchEnabled, forKey: "powerMatchEnabled")
        }
    }

    public var metricsSettings: MetricsSettings {
        MetricsSettings(userFTP: userFTP, userWeight: userWeight, ftpAltitude: ftpAltitude)
    }

    // MARK: - Explicit Setters for UI

    public func setUserFTP(_ value: Double) { userFTP = value }
    public func setMaxHR(_ value: Int) { maxHR = value }
    public func setUserLTHR(_ value: Int) { userLTHR = value }
    public func setAltitudeOverride(_ value: Double?) { altitudeOverride = value }
    public func setUserWeight(_ value: Double) { userWeight = value }
    public func setFTPAltitude(_ value: Double) { ftpAltitude = value }
    public func setGeminiApiKey(_ value: String?) { geminiApiKey = value }
    public func setUnitSystem(_ value: UnitSystem) { unitSystem = value }
    public func setAudioCuesEnabled(_ value: Bool) { audioCuesEnabled = value }
    public func setAutoStartOnPedaling(_ value: Bool) { autoStartOnPedaling = value }
    public func setScaleErgToAltitude(_ value: Bool) { scaleErgToAltitude = value }
    public func setPowerMatchEnabled(_ value: Bool) { powerMatchEnabled = value }

    public init(defaults: UserDefaults = .standard, secretStore: any SecretStoring = KeychainSecretStore()) {
        self.defaults = defaults
        self.secretStore = secretStore
        self.geminiApiKey = secretStore.readString(service: "com.fitnessdevicelab.gemini", account: "api_key")

        let savedFTP = defaults.double(forKey: "userFTP")
        self.userFTP = savedFTP > 0 ? savedFTP : 250.0
        
        let savedHR = defaults.integer(forKey: "maxHeartRate")
        self.maxHR = savedHR > 0 ? savedHR : 190
        
        let savedLTHR = defaults.integer(forKey: "userLTHR")
        self.userLTHR = savedLTHR > 0 ? savedLTHR : 170
        
        let savedAlt = defaults.object(forKey: "altitudeOverride") as? Double
        self.altitudeOverride = savedAlt
        
        let savedWeight = defaults.double(forKey: "userWeight")
        self.userWeight = savedWeight > 0 ? savedWeight : 75.0
        
        let savedFTPAlt = defaults.double(forKey: "ftpAltitude")
        self.ftpAltitude = savedFTPAlt // Can be 0
        
        let savedUnitRaw = defaults.string(forKey: "unitSystem")
        self.unitSystem = savedUnitRaw.flatMap(UnitSystem.init(rawValue:)) ?? .metric
        
        if defaults.object(forKey: "audioCuesEnabled") != nil {
            self.audioCuesEnabled = defaults.bool(forKey: "audioCuesEnabled")
        } else {
            self.audioCuesEnabled = true
        }
        
        self.autoStartOnPedaling = defaults.bool(forKey: "autoStartOnPedaling")
        self.scaleErgToAltitude = defaults.bool(forKey: "scaleErgToAltitude")
        self.powerMatchEnabled = defaults.bool(forKey: "powerMatchEnabled")
    }
}
