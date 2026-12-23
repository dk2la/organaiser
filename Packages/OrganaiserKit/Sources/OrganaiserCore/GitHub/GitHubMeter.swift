import Foundation

/// The one way to GitHub for everything that uses the token: it passes requests on, keeps a rate limit for all of them,
/// and counts what they cost.
///
/// GitHub allows 5,000 requests an hour, shared by everything the user runs, such as a second Mac. An answer that
/// nothing changed is free.
actor GitHubMeter: GitHubClient {
    /// How many requests that cost something are made for the schedule in an hour, spread evenly.
    static let perHour: Double = 1_500
    /// How many of them can come at once after a quiet time.
    static let burst: Double = 500
    /// How many items GitHub gives per page. Every page is a request.
    private static let pageSize = 100

    private let client: any GitHubClient
    private let clock: any WallClock
    private var limit: (kind: GitHubRateLimit, retryAt: Date)?
    private var room = GitHubMeter.burst
    private var filledAt: Date?

    init(client: any GitHubClient, clock: any WallClock) {
        self.client = client
        self.clock = clock
    }

    /// Whether the schedule may ask for more now. What the user asks for is done anyway, and counts too.
    var hasRoom: Bool {
        fill()
        return room >= 1
    }

    private func fill() {
        let now = clock.now
        let time = filledAt.map { max(0, now.timeIntervalSince($0)) } ?? 0
        room = min(Self.burst, room + time / 3_600 * Self.perHour)
        filledAt = now
    }

    private func charge(_ items: Int) {
        fill()
        let pages = max(1, (items + Self.pageSize - 1) / Self.pageSize)
        // However much the user asked for, the schedule goes on within twenty minutes.
        room = max(-Self.burst, room - Double(pages))
    }

    /// Makes one request, unless a rate limit still has to pass: then it fails with that at once.
    private func ask<Value: Sendable>(_ request: () async throws -> Value) async throws -> Value {
        if let limit, limit.retryAt > clock.now { throw GitHubError.rateLimited(limit.kind, retryAt: limit.retryAt) }
        do {
            return try await request()
        } catch {
            charge(1)
            if case .rateLimited(let kind, let retryAt) = error as? GitHubError { limit = (kind, retryAt) }
            throw error
        }
    }

    private func askForItem<Value>(
        _ request: () async throws -> GitHubAnswer<Value>
    ) async throws -> GitHubAnswer<Value> {
        let answer = try await ask(request)
        if case .changed = answer { charge(1) }
        return answer
    }

    private func askForList<Item>(
        _ request: () async throws -> GitHubAnswer<[Item]>
    ) async throws -> GitHubAnswer<[Item]> {
        let answer = try await ask(request)
        if case .changed(let items, _) = answer { charge(items.count) }
        return answer
    }

    // MARK: GitHubClient

    func repositoryID(
        of repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<Int> {
        try await askForItem { try await client.repositoryID(of: repository, validator: validator) }
    }

    func pullRequests(
        in repository: GitHubRepository, updatedSince date: Date?, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubPullRequest]> {
        try await askForList {
            try await client.pullRequests(in: repository, updatedSince: date, validator: validator)
        }
    }

    func pullRequest(
        _ number: Int, in repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<GitHubPullRequest> {
        try await askForItem { try await client.pullRequest(number, in: repository, validator: validator) }
    }

    func commits(
        in repository: GitHubRepository, on branch: String?, since date: Date?, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubCommit]> {
        try await askForList {
            try await client.commits(in: repository, on: branch, since: date, validator: validator)
        }
    }

    func branches(
        in repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubBranch]> {
        try await askForList { try await client.branches(in: repository, validator: validator) }
    }

    func pullRequests(with sha: String, in repository: GitHubRepository) async throws -> [GitHubPullRequest] {
        let found = try await ask { try await client.pullRequests(with: sha, in: repository) }
        charge(found.count)
        return found
    }

    func issues(
        in repository: GitHubRepository, updatedSince date: Date?, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubIssue]> {
        try await askForList { try await client.issues(in: repository, updatedSince: date, validator: validator) }
    }

    func openIssues(in repository: GitHubRepository) async throws -> [GitHubIssue] {
        let found = try await ask { try await client.openIssues(in: repository) }
        charge(found.count)
        return found
    }

    func subIssues(
        of number: Int, in repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubIssue]> {
        try await askForList { try await client.subIssues(of: number, in: repository, validator: validator) }
    }

    func comments(
        on number: Int, in repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubComment]> {
        try await askForList { try await client.comments(on: number, in: repository, validator: validator) }
    }
}
