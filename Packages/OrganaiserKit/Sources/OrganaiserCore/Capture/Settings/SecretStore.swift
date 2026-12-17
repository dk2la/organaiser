import Foundation

/// An API key the user enters for Capture. The raw value is the Keychain account name.
public enum CaptureSecret: String, CaseIterable, Identifiable, Sendable {
    case openRouter = "openrouter"
    case elevenLabs = "elevenlabs"

    public var id: String { rawValue }

    /// The name shown next to the key field in settings.
    public var title: String {
        switch self {
        case .openRouter: "OpenRouter API key"
        case .elevenLabs: "ElevenLabs API key"
        }
    }
}

/// Where Capture API keys live. Production uses the Keychain with iCloud Keychain sync;
/// tests use `InMemorySecretStore`. Implementations must never log the values.
public protocol SecretStore: Sendable {
    func secret(for key: CaptureSecret) throws -> String?
    func setSecret(_ value: String, for key: CaptureSecret) throws
    func deleteSecret(for key: CaptureSecret) throws
}

/// A `SecretStore` kept in memory, for tests and previews.
public final class InMemorySecretStore: SecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [CaptureSecret: String]

    public init(_ values: [CaptureSecret: String] = [:]) {
        self.values = values
    }

    public func secret(for key: CaptureSecret) throws -> String? {
        lock.withLock { values[key] }
    }

    public func setSecret(_ value: String, for key: CaptureSecret) throws {
        lock.withLock { values[key] = value }
    }

    public func deleteSecret(for key: CaptureSecret) throws {
        lock.withLock { values[key] = nil }
    }
}
