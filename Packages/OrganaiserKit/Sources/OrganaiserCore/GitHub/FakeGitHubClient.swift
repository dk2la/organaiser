import Foundation

/// A `GitHubClient` with repositories kept in memory, for tests and previews. It orders, cuts off
/// and recognizes unchanged answers like the real one. A repository exists once something is set in it.
public actor FakeGitHubClient: GitHubClient {
    private struct Contents {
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
    private var error: GitHubError?
    /// How many requests were made, failed ones included.
    public private(set) var requestCount = 0

    public init() {}

    // MARK: Setting up

    /// Makes every request fail with `error` until it is set to nil.
    public func fail(with error: GitHubError?) {
        self.error = error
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
        change(&repositories[repository, default: Contents()])
        repositories[repository]?.version += 1
    }

    // MARK: GitHubClient

    public func pullRequests(
        in repository: GitHubRepository, updatedSince date: Date?, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubPullRequest]> {
        try answer(repository, validator) { contents in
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
        try answer(repository, validator) { contents in
            guard var pullRequest = contents.pullRequests.first(where: { $0.number == number })
            else { throw GitHubError.itemNotFound(repository, number: number) }
            pullRequest.mergeState = pullRequest.mergeState ?? .unknown
            return pullRequest
        }
    }

    public func commits(
        in repository: GitHubRepository, on branch: String?, since date: Date?, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubCommit]> {
        try answer(repository, validator) { contents in
            (contents.commits[branch] ?? []).filter { $0.committedAt >= date ?? .distantPast }
        }
    }

    /// The branches that commits were set on.
    public func branches(
        in repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubBranch]> {
        try answer(repository, validator) { contents in
            contents.commits.compactMap { name, commits in
                guard let name, let tip = commits.first else { return nil }
                return GitHubBranch(name: name, sha: tip.sha)
            }.sorted { $0.name < $1.name }
        }
    }

    public func pullRequests(with sha: String, in repository: GitHubRepository) async throws -> [GitHubPullRequest] {
        guard case .changed(let found, _) = try answer(repository, nil, { contents in
            let numbers = contents.pullRequestsOfCommits[sha] ?? []
            return contents.pullRequests.filter { numbers.contains($0.number) }
        }) else { return [] }
        return found
    }

    public func issues(
        in repository: GitHubRepository, updatedSince date: Date?, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubIssue]> {
        try answer(repository, validator) { contents in
            contents.issues.filter { $0.updatedAt >= date ?? .distantPast }.sorted { $0.updatedAt > $1.updatedAt }
        }
    }

    public func subIssues(
        of number: Int, in repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubIssue]> {
        try answer(repository, validator) { $0.subIssues[number] ?? [] }
    }

    public func comments(
        on number: Int, in repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubComment]> {
        try answer(repository, validator) { $0.comments[number] ?? [] }
    }

    private func answer<Value>(
        _ repository: GitHubRepository, _ validator: GitHubValidator?, _ read: (Contents) throws -> Value
    ) throws -> GitHubAnswer<Value> {
        requestCount += 1
        if let error { throw error }
        guard let contents = repositories[repository] else { throw GitHubError.repositoryNotFound(repository) }
        let current = GitHubValidator(rawValue: "\"\(contents.version)\"")
        guard validator != current else { return .unchanged }
        return .changed(try read(contents), validator: current)
    }
}
