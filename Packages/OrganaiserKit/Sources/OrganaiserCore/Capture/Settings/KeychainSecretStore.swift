import Foundation
import Security

/// Keeps Capture API keys in the Keychain as synchronizable items, so iCloud Keychain
/// carries them to the user's other devices.
///
/// The Mac and iOS apps share the bundle ID `com.dk2la.organaiser`, so with the same Team ID
/// both use the same default access group and see each other's items. Unsigned builds have no
/// keychain entitlement and get `errSecMissingEntitlement`; tests use `InMemorySecretStore`.
/// Values are never logged and errors carry only the OSStatus.
public struct KeychainSecretStore: SecretStore {
    public static let service = "com.dk2la.organaiser.capture"

    public init() {}

    public func secret(for key: CaptureSecret) throws -> String? {
        var query = baseQuery(for: key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data else { return nil }
            return String(data: data, encoding: .utf8)
        case errSecItemNotFound:
            return nil
        default:
            throw KeychainError(status: status)
        }
    }

    public func setSecret(_ value: String, for key: CaptureSecret) throws {
        let data = Data(value.utf8)
        let update = [kSecValueData as String: data] as CFDictionary
        let status = SecItemUpdate(baseQuery(for: key) as CFDictionary, update)
        switch status {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            var item = baseQuery(for: key)
            item[kSecValueData as String] = data
            // Synchronizable items must not use a ...ThisDeviceOnly accessibility.
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            let addStatus = SecItemAdd(item as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw KeychainError(status: addStatus) }
        default:
            throw KeychainError(status: status)
        }
    }

    public func deleteSecret(for key: CaptureSecret) throws {
        let status = SecItemDelete(baseQuery(for: key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError(status: status)
        }
    }

    private func baseQuery(for key: CaptureSecret) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: key.rawValue,
            kSecAttrSynchronizable as String: true,
            // On macOS, without this the item lands in the legacy file keychain and never syncs.
            kSecUseDataProtectionKeychain as String: true
        ]
    }
}

/// A Keychain call failed. Carries only the status code, never the key.
public struct KeychainError: Error, Equatable, LocalizedError, CustomStringConvertible {
    public let status: OSStatus

    public init(status: OSStatus) {
        self.status = status
    }

    /// User-facing English: why the key could not be read or saved.
    public var errorDescription: String? {
        if status == errSecMissingEntitlement {
            return "This build of Organaiser cannot use the Keychain, so it cannot keep API keys. "
                + "Unsigned builds (for example from run.sh) have no Keychain access; use a signed build."
        }
        return "The Keychain could not be used: \(systemMessage)"
    }

    public var description: String {
        "Keychain error \(status): \(systemMessage)"
    }

    private var systemMessage: String {
        SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)"
    }
}
