import Foundation

/// A `GitHubClient` with repositories kept in memory, for tests and previews. It orders, cuts off
/// and recognizes unchanged answers like the real one. A repository exists once something is set in it.
public actor FakeGitHubClient: GitHubClient {
    /// What was asked for.
    public enum Request: Hashable, Sendable {
        case repository, pullRequests, commits, branches, pullRequestsOfCommit, issues, subIssues, comments
        case pullRequest(Int)
    }

    private struct Contents {
        /// GitHub's id of the repository.
        var id: Int
        var pullRequests: [GitHubPullRequest] = []
        var issues: [GitHubIssue] = []
        /// By branch; nil is the default branch.
        var commits: [String?: [GitHubCommit]] = [:]
        /// The numbers of the pull requests a commit came with, by hash.
        var pullRequestsOfCommits: [String: [Int]] = [:]
        var subIssues: [Int: [GitHubIssue]] = [:]
        var comments: [Int: [GitHubComment]] = [:]
        /// Counts the changes: the validator of every answer.
        var version = 0
    }

    private var repositories: [GitHubRepository: Contents] = [:]
    /// The present name of repositories that were renamed, by the name they had.
    private var newNames: [GitHubRepository: GitHubRepository] = [:]
    private var lastID = 40
    private var error: GitHubError?
    private var errors: [Request: GitHubError] = [:]
    /// By repository; the errors of all its requests are under nil.
    private var errorsOfRepositories: [GitHubRepository: [Request?: GitHubError]] = [:]
    /// The requests that were made, failed ones included.
    public private(set) var requests: [Request] = []
    public var requestCount: Int { requests.count }

    public init() {}

    // MARK: Setting up

    /// Makes every request fail with `error` until it is set to nil.
    public func fail(with error: GitHubError?) {
        self.error = error
    }

    /// Makes only the requests of one kind fail with `error` until it is set to nil.
    public func fail(_ request: Request, with error: GitHubError?) {
        errors[request] = error
    }

    /// Makes the requests of one kind, or all for nil, fail in one repository until `error` is set to nil.
    public func fail(_ request: Request?, in repository: GitHubRepository, with error: GitHubError?) {
        errorsOfRepositories[repository, default: [:]][request] = error
    }

    /// Renames a repository. Like GitHub it answers under the old name too, until another repository takes that.
    public func rename(_ repository: GitHubRepository, to name: GitHubRepository) {
        repositories[name] = repositories.removeValue(forKey: repository)
        newNames[repository] = name
    }

    /// Puts another, empty repository in the place of the one with this name.
    public func replace(_ repository: GitHubRepository) {
        repositories[repository] = nil
        newNames[repository] = nil
        change(repository) { _ in }
    }

    public func set(_ pullRequests: [GitHubPullRequest], in repository: GitHubRepository) {
        change(repository) { $0.pullRequests = pullRequests }
    }

    public func set(_ issues: [GitHubIssue], in repository: GitHubRepository) {
        change(repository) { $0.issues = issues }
    }

    /// Sets the commits of a branch, the newest first; nil is the default branch.
    public func set(_ commits: [GitHubCommit], on branch: String?, in repository: GitHubRepository) {
        change(repository) { $0.commits[branch] = commits }
    }

    /// Says which pull requests a commit came with.
    public func set(pullRequests numbers: [Int], ofCommit sha: String, in repository: GitHubRepository) {
        change(repository) { $0.pullRequestsOfCommits[sha] = numbers }
    }

    public func set(_ issues: [GitHubIssue], asSubIssuesOf number: Int, in repository: GitHubRepository) {
        change(repository) { $0.subIssues[number] = issues }
    }

    public func set(_ comments: [GitHubComment], on number: Int, in repository: GitHubRepository) {
        change(repository) { $0.comments[number] = comments }
    }

    private func change(_ repository: GitHubRepository, _ change: (inout Contents) -> Void) {
        let name = newNames[repository] ?? repository
        var contents = repositories[name] ?? Contents(id: newID(), version: lastID * 1_000)
        change(&contents)
        contents.version += 1
        repositories[name] = contents
    }

    private func newID() -> Int {
        lastID += 1
        return lastID
    }

    // MARK: GitHubClient

    public func repositoryID(
        of repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<Int> {
        try answer(.repository, repository, validator) { $0.id }
    }

    public func pullRequests(
        in repository: GitHubRepository, updatedSince date: Date?, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubPullRequest]> {
        try answer(.pullRequests, repository, validator) { contents in
            contents.pullRequests.filter { $0.updatedAt >= date ?? .distantPast }
                .sorted { $0.updatedAt > $1.updatedAt }
                .map { pullRequest in
                    var pullRequest = pullRequest
                    pullRequest.mergeState = nil
                    return pullRequest
                }
        }
    }

    public func pullRequest(
        _ number: Int, in repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<GitHubPullRequest> {
        try answer(.pullRequest(number), repository, validator) { contents in
            guard var pullRequest = contents.pullRequests.first(where: { $0.number == number })
            else { throw GitHubError.itemNotFound(repository, number: number) }
            pullRequest.mergeState = pullRequest.mergeState ?? .unknown
            return pullRequest
        }
    }

    public func commits(
        in repository: GitHubRepository, on branch: String?, since date: Date?, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubCommit]> {
        try answer(.commits, repository, validator) { contents in
            (contents.commits[branch] ?? []).filter { $0.committedAt >= date ?? .distantPast }
        }
    }

    /// The branches that commits were set on.
    public func branches(
        in repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubBranch]> {
        try answer(.branches, repository, validator) { contents in
            contents.commits.compactMap { name, commits in
                guard let name, let tip = commits.first else { return nil }
                return GitHubBranch(name: name, sha: tip.sha)
            }.sorted { $0.name < $1.name }
        }
    }

    public func pullRequests(with sha: String, in repository: GitHubRepository) async throws -> [GitHubPullRequest] {
        guard case .changed(let found, _) = try answer(.pullRequestsOfCommit, repository, nil, { contents in
            let numbers = contents.pullRequestsOfCommits[sha] ?? []
            return contents.pullRequests.filter { numbers.contains($0.number) }
        }) else { return [] }
        return found
    }

    public func issues(
        in repository: GitHubRepository, updatedSince date: Date?, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubIssue]> {
        try answer(.issues, repository, validator) { contents in
            contents.issues.filter { $0.updatedAt >= date ?? .distantPast }.sorted { $0.updatedAt > $1.updatedAt }
        }
    }

    public func subIssues(
        of number: Int, in repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubIssue]> {
        try answer(.subIssues, repository, validator) { $0.subIssues[number] ?? [] }
    }

    public func comments(
        on number: Int, in repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubComment]> {
        try answer(.comments, repository, validator) { $0.comments[number] ?? [] }
    }

    private func answer<Value>(
        _ request: Request, _ repository: GitHubRepository, _ validator: GitHubValidator?,
        _ read: (Contents) throws -> Value
    ) throws -> GitHubAnswer<Value> {
        requests.append(request)
        let own = errorsOfRepositories[repository]
        if let error = error ?? errors[request] ?? own?[request] ?? own?[nil] { throw error }
        guard let contents = repositories[newNames[repository] ?? repository]
        else { throw GitHubError.repositoryNotFound(repository) }
        let current = GitHubValidator(rawValue: "\"\(contents.version)\"")
        guard validator != current else { return .unchanged }
        return .changed(try read(contents), validator: current)
    }
}
