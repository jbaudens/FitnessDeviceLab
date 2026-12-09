import Foundation
import Security

public enum KeychainHelper {
    public static func save(_ data: Data, service: String, account: String) {
        let query = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data
        ] as [String: Any]

        SecItemDelete(query as CFDictionary)
        SecItemAdd(query as CFDictionary, nil)
    }

    public static func read(service: String, account: String) -> Data? {
        let query = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ] as [String: Any]

        var dataTypeRef: AnyObject?
        let status: OSStatus = SecItemCopyMatching(query as CFDictionary, &dataTypeRef)

        if status == noErr {
            return dataTypeRef as? Data
        } else {
            return nil
        }
    }
    
    public static func delete(service: String, account: String) {
        let query = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ] as [String: Any]
        SecItemDelete(query as CFDictionary)
    }
}

extension KeychainHelper {
    public static func saveString(_ string: String, service: String, account: String) {
        if let data = string.data(using: .utf8) {
            save(data, service: service, account: account)
        }
    }
    
    public static func readString(service: String, account: String) -> String? {
        if let data = read(service: service, account: account) {
            return String(data: data, encoding: .utf8)
        }
        return nil
    }
}

/// Production `SecretStoring` implementation backed by the Apple Keychain.
public struct KeychainSecretStore: SecretStoring {
    public init() {}
    
    public func saveString(_ value: String, service: String, account: String) {
        KeychainHelper.saveString(value, service: service, account: account)
    }
    
    public func readString(service: String, account: String) -> String? {
        KeychainHelper.readString(service: service, account: account)
    }
    
    public func delete(service: String, account: String) {
        KeychainHelper.delete(service: service, account: account)
    }
}

/// In-memory `SecretStoring` implementation for unit tests and isolated UI test runs.
@MainActor
public final class InMemorySecretStore: SecretStoring {
    private var storage: [String: String] = [:]
    
    public init(initialValues: [String: String] = [:]) {
        self.storage = initialValues
    }
    
    private func key(service: String, account: String) -> String {
        "\(service)::\(account)"
    }
    
    public func saveString(_ value: String, service: String, account: String) {
        storage[key(service: service, account: account)] = value
    }
    
    public func readString(service: String, account: String) -> String? {
        storage[key(service: service, account: account)]
    }
    
    public func delete(service: String, account: String) {
        storage.removeValue(forKey: key(service: service, account: account))
    }
}
