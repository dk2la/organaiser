import Foundation

/// The non-secret Capture choices: which LLM model and which STT provider to use.
public struct CapturePreferences: Equatable, Sendable {
    public var llmModelID: String
    public var sttProvider: STTProvider

    public init(llmModelID: String = LLMModel.defaultID, sttProvider: STTProvider = .default) {
        self.llmModelID = llmModelID
        self.sttProvider = sttProvider
    }
}

/// Where `CapturePreferences` are kept between launches.
public protocol CapturePreferencesStore: Sendable {
    func load() -> CapturePreferences
    func save(_ preferences: CapturePreferences)
}

/// A `CapturePreferencesStore` kept in memory, for tests and previews.
public final class InMemoryCapturePreferencesStore: CapturePreferencesStore, @unchecked Sendable {
    private let lock = NSLock()
    private var preferences: CapturePreferences

    public init(_ preferences: CapturePreferences = CapturePreferences()) {
        self.preferences = preferences
    }

    public func load() -> CapturePreferences {
        lock.withLock { preferences }
    }

    public func save(_ preferences: CapturePreferences) {
        lock.withLock { self.preferences = preferences }
    }
}
