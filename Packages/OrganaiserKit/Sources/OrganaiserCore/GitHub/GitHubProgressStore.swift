import Foundation

/// Remembers on this device up to which update each repository was read.
public protocol GitHubProgressStore: Sendable {
    /// By `owner/name` in lowercase.
    func load() -> [String: Date]
    func save(_ readUntil: [String: Date])
}

public final class InMemoryGitHubProgressStore: GitHubProgressStore, @unchecked Sendable {
    private let lock = NSLock()
    private var readUntil: [String: Date] = [:]

    public init() {}

    public func load() -> [String: Date] { lock.withLock { readUntil } }

    public func save(_ readUntil: [String: Date]) { lock.withLock { self.readUntil = readUntil } }
}

public struct UserDefaultsGitHubProgressStore: GitHubProgressStore, @unchecked Sendable {
    private static let key = "gitHubReadUntil"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> [String: Date] {
        defaults.dictionary(forKey: Self.key) as? [String: Date] ?? [:]
    }

    public func save(_ readUntil: [String: Date]) {
        defaults.set(readUntil, forKey: Self.key)
    }
}
