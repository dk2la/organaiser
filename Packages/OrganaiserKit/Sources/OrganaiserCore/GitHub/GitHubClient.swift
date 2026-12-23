import Foundation

/// The GitHub boundary. It only reads: nothing in Organaiser can change anything on GitHub.
/// Production: `GitHubRESTClient`; tests and previews: `FakeGitHubClient`. Both throw `GitHubError`.
///
/// Every request takes the validator of the previous answer to the same request, so that an unchanged
/// answer costs nothing of the rate limit. Pass nil to read again regardless, which is also needed
/// when asking for older items than last time.
public protocol GitHubClient: Sendable {
    /// GitHub's id of the repository that has this name now. It stays when the repository is renamed, and then the
    /// old name still leads to it, until somebody else gives that name to another repository.
    func repositoryID(
        of repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<Int>

    /// Pull requests in any state updated at or after `date` (all of them for nil), the latest update
    /// first. Their `mergeState` is nil.
    func pullRequests(
        in repository: GitHubRepository, updatedSince date: Date?, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubPullRequest]>

    /// One pull request with its `mergeState`.
    func pullRequest(
        _ number: Int, in repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<GitHubPullRequest>

    /// Commits on a branch (nil for the default branch) committed at or after `date`, the newest first.
    /// A commit can be pushed long after it was made, so leave room in `date` and tell commits already
    /// seen by their `sha`.
    func commits(
        in repository: GitHubRepository, on branch: String?, since date: Date?, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubCommit]>

    /// All branches with the commit each of them is at.
    func branches(
        in repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubBranch]>

    /// The pull requests a commit came with: the merged one once it is on the default branch, before that also open
    /// ones. None for a commit that was pushed without one.
    func pullRequests(with sha: String, in repository: GitHubRepository) async throws -> [GitHubPullRequest]

    /// Issues in any state updated at or after `date` (all of them for nil), the latest update first.
    /// An issue that is missing here was not necessarily deleted.
    func issues(
        in repository: GitHubRepository, updatedSince date: Date?, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubIssue]>

    /// The issues that are open now, however old they are, the latest update first.
    func openIssues(in repository: GitHubRepository) async throws -> [GitHubIssue]

    /// The sub-issues of an issue in GitHub's order. They can belong to other repositories, so
    /// compare them by `id`, not by `number`.
    func subIssues(
        of number: Int, in repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubIssue]>

    /// All comments on an issue, the oldest first.
    func comments(
        on number: Int, in repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubComment]>
}

extension GitHubClient {
    public func openIssues(in repository: GitHubRepository) async throws -> [GitHubIssue] {
        guard case .changed(let issues, _) = try await issues(in: repository, updatedSince: nil, validator: nil)
        else { return [] }
        return issues.filter { $0.state == .open }
    }
}

/// An answer to a request that may have named the version the caller already has.
public enum GitHubAnswer<Value: Sendable>: Sendable {
    /// Nothing changed since the answer the validator came from.
    case unchanged
    /// The current value, and the validator for the next request if GitHub gave a usable one.
    case changed(Value, validator: GitHubValidator?)
}

extension GitHubAnswer: Equatable where Value: Equatable {}

/// Identifies one version of an answer (GitHub's ETag). It belongs to the request it came from.
public struct GitHubValidator: RawRepresentable, Hashable, Codable, Sendable {
    public var rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }
}

/// A personal access token. It prints as a placeholder, so it cannot end up in a log or an error by
/// accident, and is not `Codable`.
public struct GitHubToken: Hashable, Sendable, CustomStringConvertible, CustomDebugStringConvertible,
    CustomReflectable {
    /// The secret itself: only for the Keychain and the `Authorization` header.
    public let secret: String

    public init(_ secret: String) {
        self.secret = secret
    }

    public var description: String { "GitHubToken(hidden)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: []) }
}
