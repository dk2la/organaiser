import Foundation

/// An issue as it was read, with its Comments once they were read too.
struct GitHubIssueReading: Sendable {
    enum Comments: Sendable {
        case notRead
        case read([GitHubComment])
        /// GitHub does not give them for this issue, e.g. because it was just moved to another repository.
        case unavailable
    }

    /// The repository it was read from.
    let repository: GitHubRepository
    /// GitHub's id of it.
    let repositoryID: Int
    let issue: GitHubIssue
    let title: String
    /// nil when there is none.
    let description: String?
    let descriptionDigest: String?
    var comments = Comments.notRead

    var itemID: String { String(issue.id) }

    init(_ issue: GitHubIssue, in repository: GitHubRepository, id: Int) {
        self.repository = repository
        repositoryID = id
        self.issue = issue
        let title = issue.title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.title = title.isEmpty ? "Issue #\(issue.number)" : title
        description = Self.text(issue.body)
        descriptionDigest = description.map { UUID(derivedFrom: $0).uuidString }
    }

    /// Text as Tasks and Comments keep it; nil when it is empty.
    static func text(_ body: String) -> String? {
        let text = body.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}

/// Reads the issues of repositories for `SyncGitHubIssues`, and keeps what it read in this run of the app, so that
/// what cannot be followed yet, such as a parent that is not here, is followed later. `GitHubReader` decides when it
/// reads, and handles errors.
actor GitHubIssueReader {
    /// How far back issues that changed are read again: a new parent or another name of a label does not count as an
    /// update on GitHub, so only the issue itself shows it.
    static let overlap: TimeInterval = 14 * 24 * 60 * 60
    /// How often all issues that Tasks follow are read again, for the same reason.
    static let fullReadInterval: TimeInterval = 24 * 60 * 60

    private struct Repository {
        var validator: GitHubValidator?
        var latestUpdate: Date?
        var hasReadOlder = false
        /// When all of them were read last.
        var fullReadAt: Date?
        /// By GitHub's id.
        var issues: [Int: GitHubIssueReading] = [:]
    }

    private let client: any GitHubClient
    private let progress: any GitHubProgressStore
    private let clock: any WallClock
    /// By `GitHubRepository.identity`.
    private var repositories: [String: Repository] = [:]
    private var sources: [GitHubIssueSource] = []

    init(client: any GitHubClient, progress: any GitHubProgressStore, clock: any WallClock) {
        self.client = client
        self.clock = clock
        self.progress = progress
    }

    /// Sets which repositories to read issues of.
    func want(_ sources: [GitHubIssueSource]) { self.sources = sources }

    /// Forgets what was read under the name: another repository has it now.
    func forget(_ name: GitHubRepository) { repositories[name.identity] = nil }

    /// Whether issues of the repository are wanted; `id` is GitHub's.
    func isWanted(_ name: GitHubRepository, id: Int) -> Bool { sources.source(of: name, id: id) != nil }

    /// Reads what changed since the last time; nothing for a repository whose issues are not wanted.
    func read(_ name: GitHubRepository, id: Int) async throws {
        guard let source = sources.source(of: name, id: id) else { return }
        let before = repositories[name.identity] ?? Repository()
        let key = "issues " + name.identity, fullKey = "all issues " + name.identity
        let known = progress.load(), now = clock.now
        let earliest = (before.latestUpdate ?? known[key]).map { $0 - Self.overlap } ?? source.since
        let isFull = now.timeIntervalSince(before.fullReadAt ?? known[fullKey] ?? .distantPast)
            >= Self.fullReadInterval
        var found: [GitHubIssue] = []
        var validator = before.validator
        var hasReadAll = false
        if case .changed(let issues, let new) = try await client.issues(
            in: name, updatedSince: earliest, validator: before.validator) {
            found = issues
            validator = new
            hasReadAll = earliest <= source.since
        }
        if isFull, !hasReadAll, case .changed(let all, _) = try await client.issues(
            in: name, updatedSince: source.since, validator: nil) { found = all }
        let older = source.includesOlder && (isFull || !before.hasReadOlder)
            ? try await client.openIssues(in: name) : []

        var repository = repositories[name.identity] ?? Repository()
        // The list of open issues was read last.
        for issue in found + older where repository.issues[issue.id]?.issue != issue {
            repository.issues[issue.id] = GitHubIssueReading(issue, in: name, id: id)
        }
        repository.validator = validator
        repository.hasReadOlder = repository.hasReadOlder || source.includesOlder
        let latest = [found.map(\.updatedAt).max(), before.latestUpdate].compactMap(\.self).max()
        repository.latestUpdate = latest
        if isFull { repository.fullReadAt = now }
        repositories[name.identity] = repository
        var reached: [String: Date] = isFull ? [fullKey: now] : [:]
        if latest != before.latestUpdate { reached[key] = latest }
        if !reached.isEmpty { progress.save(progress.load().merging(reached) { $1 }) }
    }

    /// What was read of the repositories whose issues are wanted, the oldest issue first.
    func readings() -> [GitHubIssueReading] {
        Set(sources.map(\.repository.identity)).flatMap { (repositories[$0]?.issues ?? [:]).values }
            .filter { isWanted($0.repository, id: $0.repositoryID) }
            .sorted { ($0.issue.createdAt, $0.issue.id) < ($1.issue.createdAt, $1.issue.id) }
    }

    /// Reads the Comments on an issue. An error that is only about this issue is noted with it.
    func readComments(on reading: GitHubIssueReading) async throws {
        var comments = GitHubIssueReading.Comments.unavailable
        do {
            if case .changed(let found, _) = try await client.comments(
                on: reading.issue.number, in: reading.repository, validator: nil) { comments = .read(found) }
        } catch GitHubError.itemNotFound {}
        let identity = reading.repository.identity
        // It may have been read anew meanwhile.
        guard repositories[identity]?.issues[reading.issue.id]?.issue == reading.issue else { return }
        repositories[identity]?.issues[reading.issue.id]?.comments = comments
    }
}
