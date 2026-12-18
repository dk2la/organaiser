import Foundation

/// Keeps `CapturePreferences` in `UserDefaults` on this device.
public struct UserDefaultsCapturePreferencesStore: CapturePreferencesStore, @unchecked Sendable {
    private static let modelKey = "capture.llmModelID"
    private static let sttProviderKey = "capture.sttProvider"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> CapturePreferences {
        var preferences = CapturePreferences()
        if let model = defaults.string(forKey: Self.modelKey), !model.isEmpty {
            preferences.llmModelID = model
        }
        if let raw = defaults.string(forKey: Self.sttProviderKey), let provider = STTProvider(rawValue: raw) {
            preferences.sttProvider = provider
        }
        return preferences
    }

    public func save(_ preferences: CapturePreferences) {
        defaults.set(preferences.llmModelID, forKey: Self.modelKey)
        defaults.set(preferences.sttProvider.rawValue, forKey: Self.sttProviderKey)
    }
}
