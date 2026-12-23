import Foundation

/// What the user changed in a Saved view and has not saved.
public struct UnsavedViewChanges: Hashable, Codable, Sendable {
    /// The settings with the changes.
    public var settings: ViewSettings
    /// The saved settings that were changed, to notice when the view changes on another device meanwhile.
    public var base: ViewSettings

    public init(settings: ViewSettings, base: ViewSettings) {
        self.settings = settings
        self.base = base
    }
}

/// Where this device keeps the unsaved changes to Saved views. They do not sync.
public protocol UnsavedViewStore: Sendable {
    func load() -> [SavedView.ID: UnsavedViewChanges]
    func save(_ changes: [SavedView.ID: UnsavedViewChanges])
}

/// An `UnsavedViewStore` kept in memory, for tests and previews.
public final class InMemoryUnsavedViewStore: UnsavedViewStore, @unchecked Sendable {
    private let lock = NSLock()
    private var changes: [SavedView.ID: UnsavedViewChanges] = [:]

    public init() {}

    public func load() -> [SavedView.ID: UnsavedViewChanges] { lock.withLock { changes } }

    public func save(_ changes: [SavedView.ID: UnsavedViewChanges]) { lock.withLock { self.changes = changes } }
}

/// Keeps the changes in `UserDefaults` on this device.
public struct UserDefaultsUnsavedViewStore: UnsavedViewStore, @unchecked Sendable {
    private static let key = "unsavedViewChanges"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> [SavedView.ID: UnsavedViewChanges] {
        defaults.data(forKey: Self.key).flatMap {
            try? JSONDecoder().decode([SavedView.ID: UnsavedViewChanges].self, from: $0)
        } ?? [:]
    }

    public func save(_ changes: [SavedView.ID: UnsavedViewChanges]) {
        defaults.set(changes.isEmpty ? nil : try? JSONEncoder().encode(changes), forKey: Self.key)
    }
}
