import Foundation
import Security

/// One secret in the Keychain, as a synchronizable item, so iCloud Keychain carries it to the user's other devices.
/// The value is never logged and errors carry only the OSStatus.
struct KeychainPassword {
    let service: String
    let account: String

    func read() throws -> String? {
        var query = baseQuery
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

    func save(_ value: String) throws {
        let data = Data(value.utf8)
        let status = SecItemUpdate(baseQuery as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        switch status {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            var item = baseQuery
            item[kSecValueData as String] = data
            // Synchronizable items must not use a ...ThisDeviceOnly accessibility.
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            let addStatus = SecItemAdd(item as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw KeychainError(status: addStatus) }
        default:
            throw KeychainError(status: status)
        }
    }

    func delete() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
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
