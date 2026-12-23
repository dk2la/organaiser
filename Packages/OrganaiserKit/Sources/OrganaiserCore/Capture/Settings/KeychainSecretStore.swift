/// Keeps Capture API keys in the Keychain as synchronizable items, so iCloud Keychain
/// carries them to the user's other devices.
///
/// The Mac and iOS apps share the bundle ID `com.dk2la.organaiser`, so with the same Team ID
/// both use the same default access group and see each other's items. Unsigned builds have no
/// keychain entitlement and get `errSecMissingEntitlement`; tests use `InMemorySecretStore`.
public struct KeychainSecretStore: SecretStore {
    public static let service = "com.dk2la.organaiser.capture"

    public init() {}

    public func secret(for key: CaptureSecret) throws -> String? { try password(for: key).read() }

    public func setSecret(_ value: String, for key: CaptureSecret) throws { try password(for: key).save(value) }

    public func deleteSecret(for key: CaptureSecret) throws { try password(for: key).delete() }

    private func password(for key: CaptureSecret) -> KeychainPassword {
        KeychainPassword(service: Self.service, account: key.rawValue)
    }
}
