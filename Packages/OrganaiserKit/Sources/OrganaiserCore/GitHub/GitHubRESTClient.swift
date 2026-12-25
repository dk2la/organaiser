import Foundation

/// The production `GitHubClient`: GitHub's REST API with a fine-grained personal access token.
/// The token is read at call time, sent only to `api.github.com` and never logged. Requests run
/// one after another, as GitHub asks.
///
/// Lists are read newest first and cut off here, not with GitHub's `since`: the address of a request
/// then stays the same from poll to poll, and only then can GitHub answer that nothing changed.
public struct GitHubRESTClient: GitHubClient {
    static let baseURL = "https://api.github.com"
    static let apiVersion = "2026-03-10"
    /// GitHub's maximum.
    private static let pageSize = "per_page=100"
    private static let byUpdate = "state=all&sort=updated&direction=desc&" + pageSize

    private let http: GitHubHTTP

    public init(
        transport: any GitHubTransport = URLSessionGitHubTransport(), clock: any WallClock = SystemWallClock(),
        token: @escaping @Sendable () throws -> GitHubToken?
    ) {
        http = GitHubHTTP(transport: transport, clock: clock, token: token)
    }

    public func repositoryID(
        of repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<Int> {
        guard let page = try await http.get(GitHubResource(repository, ""), validator: validator)
        else { return .unchanged }
        return .changed(try page.decode(RepositoryAnswer.self).id, validator: page.validator)
    }

    public func pullRequests(
        in repository: GitHubRepository, updatedSince date: Date?, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubPullRequest]> {
        try await list(
            PullRequestAnswer.self, GitHubResource(repository, "pulls?" + Self.byUpdate), validator: validator,
            order: .byUpdate(since: date)
        ).map { $0.map(\.pullRequest) }
    }

    public func pullRequest(
        _ number: Int, in repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<GitHubPullRequest> {
        let resource = GitHubResource(repository, "pulls/\(number)", item: number)
        guard let page = try await http.get(resource, validator: validator) else { return .unchanged }
        return .changed(try page.decode(PullRequestAnswer.self).pullRequest, validator: page.validator)
    }

    public func commits(
        in repository: GitHubRepository, on branch: String?, since date: Date?, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubCommit]> {
        let onBranch = branch.map { "sha=\(GitHubResource.encoded($0))&" } ?? ""
        do {
            return try await list(
                CommitAnswer.self, GitHubResource(repository, "commits?" + onBranch + Self.pageSize),
                validator: validator, order: .byHistory(since: date)
            ).map { $0.map(\.gitHubCommit) }
        } catch GitHubError.http(status: 409, _) {
            // The repository is empty.
            return .changed([], validator: nil)
        }
    }

    public func branches(
        in repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubBranch]> {
        try await list(
            BranchAnswer.self, GitHubResource(repository, "branches?" + Self.pageSize), validator: validator,
            order: .other
        ).map { $0.map(\.branch) }
    }

    public func pullRequests(with sha: String, in repository: GitHubRepository) async throws -> [GitHubPullRequest] {
        let resource = GitHubResource(
            repository, "commits/\(GitHubResource.encoded(sha))/pulls?" + Self.pageSize)
        guard case .changed(let found, _) = try await list(
            PullRequestAnswer.self, resource, validator: nil, order: .other) else { return [] }
        return found.map(\.pullRequest)
    }

    public func issues(
        in repository: GitHubRepository, updatedSince date: Date?, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubIssue]> {
        try await list(
            IssueAnswer.self, GitHubResource(repository, "issues?" + Self.byUpdate), validator: validator,
            order: .byUpdate(since: date)
        ).map { $0.filter { !$0.isPullRequest }.map(\.issue) }
    }

    public func openIssues(in repository: GitHubRepository) async throws -> [GitHubIssue] {
        let resource = GitHubResource(
            repository, "issues?state=open&sort=updated&direction=desc&" + Self.pageSize)
        guard case .changed(let issues, _) = try await list(
            IssueAnswer.self, resource, validator: nil, order: .byUpdate(since: nil)) else { return [] }
        return issues.filter { !$0.isPullRequest }.map(\.issue)
    }

    public func subIssues(
        of number: Int, in repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubIssue]> {
        try await list(
            IssueAnswer.self, GitHubResource(repository, "issues/\(number)/sub_issues?" + Self.pageSize, item: number),
            validator: validator, order: .other
        ).map { $0.map(\.issue) }
    }

    public func comments(
        on number: Int, in repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubComment]> {
        try await list(
            CommentAnswer.self, GitHubResource(repository, "issues/\(number)/comments?" + Self.pageSize, item: number),
            validator: validator, order: .other
        ).map { $0.map(\.comment) }
    }

    // MARK: Lists

    /// How GitHub orders a list, which decides where reading may stop and what its first page proves.
    private enum ListOrder {
        /// The latest update first: any change shows on the first page.
        case byUpdate(since: Date?)
        /// Commits, the tip of the branch first: a push shows on the first page. Their dates are
        /// not strictly descending.
        case byHistory(since: Date?)
        /// Anything else: a change can be on any page.
        case other

        var earliest: Date? {
            switch self {
            case .byUpdate(let date), .byHistory(let date): date
            case .other: nil
            }
        }

        func isRead(after dates: [Date]) -> Bool {
            guard let earliest else { return false }
            return switch self {
            case .byUpdate: dates.last.map { $0 < earliest } ?? false
            case .byHistory: !dates.isEmpty && dates.allSatisfy { $0 < earliest }
            case .other: false
            }
        }
    }

    /// Reads a list page by page until its end or the earliest date asked for.
    private func list<Item: GitHubListItem>(
        _ type: Item.Type, _ resource: GitHubResource, validator: GitHubValidator?, order: ListOrder
    ) async throws -> GitHubAnswer<[Item]> {
        guard let first = try await http.get(resource, validator: validator) else { return .unchanged }
        var page = first
        var items: [Item] = []
        // An item updated while the pages are read pushes others to a page that comes later.
        var seenIDs: Set<Item.ID> = []
        var seenPages: Set<URL> = []
        while true {
            let onPage = try page.decode([Item].self)
            items += onPage.filter { seenIDs.insert($0.id).inserted }
            guard let next = page.next, !order.isRead(after: onPage.map(\.date)) else { break }
            guard seenPages.insert(next).inserted, let nextPage = try await http.get(resource, at: next)
            else { throw GitHubError.invalidResponse }
            page = nextPage
        }
        if let earliest = order.earliest { items.removeAll { $0.date < earliest } }
        let firstPageProvesAll = if case .other = order { seenPages.isEmpty } else { true }
        return .changed(items, validator: firstPageProvesAll ? first.validator : nil)
    }
}

private extension GitHubAnswer {
    func map<Other>(_ transform: (Value) -> Other) -> GitHubAnswer<Other> {
        switch self {
        case .unchanged: .unchanged
        case .changed(let value, let validator): .changed(transform(value), validator: validator)
        }
    }
}
