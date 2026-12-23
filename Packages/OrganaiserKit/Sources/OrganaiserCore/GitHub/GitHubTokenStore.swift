import Foundation

/// Where the user's GitHub token lives. It goes from here to `GitHubRESTClient` and nowhere else: no command takes or
/// returns it. Implementations must never log it.
public protocol GitHubTokenStore: Sendable {
    func token() throws -> GitHubToken?
    func setToken(_ token: GitHubToken) throws
    func deleteToken() throws
}

/// Keeps the token in the Keychain. iCloud Keychain carries it to the user's other Macs. Unsigned builds have no
/// Keychain access and get a `KeychainError`; tests use `InMemoryGitHubTokenStore`.
public struct KeychainGitHubTokenStore: GitHubTokenStore {
    private let password = KeychainPassword(service: "com.dk2la.organaiser.github", account: "token")

    public init() {}

    public func token() throws -> GitHubToken? { try password.read().map(GitHubToken.init) }

    public func setToken(_ token: GitHubToken) throws { try password.save(token.secret) }

    public func deleteToken() throws { try password.delete() }
}

/// A `GitHubTokenStore` kept in memory, for tests and previews.
public final class InMemoryGitHubTokenStore: GitHubTokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: GitHubToken?

    public init(_ token: GitHubToken? = nil) {
        value = token
    }

    public func token() throws -> GitHubToken? { lock.withLock { value } }

    public func setToken(_ token: GitHubToken) throws { lock.withLock { value = token } }

    public func deleteToken() throws { lock.withLock { value = nil } }
}
