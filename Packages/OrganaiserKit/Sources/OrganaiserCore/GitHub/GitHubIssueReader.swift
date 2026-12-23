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
    let issue: GitHubIssue
    let title: String
    /// nil when there is none.
    let description: String?
    let descriptionDigest: String?
    var comments = Comments.notRead

    var itemID: String { String(issue.id) }

    init(_ issue: GitHubIssue, in repository: GitHubRepository) {
        self.repository = repository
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
    /// How far back issues that changed are read again: a new parent does not count as an update on GitHub, so only the
    /// issue itself shows it.
    static let overlap: TimeInterval = 14 * 24 * 60 * 60

    private struct Repository {
        var validator: GitHubValidator?
        var latestUpdate: Date?
        var hasReadOlder = false
        /// By GitHub's id.
        var issues: [Int: GitHubIssueReading] = [:]
    }

    private let client: any GitHubClient
    private let progress: any GitHubProgressStore
    /// By `GitHubRepository.identity`.
    private var repositories: [String: Repository] = [:]
    private var sources: [String: GitHubIssueSource] = [:]

    init(client: any GitHubClient, progress: any GitHubProgressStore) {
        self.client = client
        self.progress = progress
    }

    /// Sets which repositories to read issues of.
    func want(_ sources: [GitHubIssueSource]) {
        self.sources = Dictionary(sources.map { ($0.repository.identity, $0) }) { first, _ in first }
    }

    /// Reads what changed since the last time; nothing for a repository whose issues are not wanted.
    func read(_ name: GitHubRepository) async throws {
        guard let source = sources[name.identity] else { return }
        let before = repositories[name.identity] ?? Repository()
        let key = "issues " + name.identity
        let earliest = (before.latestUpdate ?? progress.load()[key]).map { $0 - Self.overlap } ?? source.since
        var found: [GitHubIssue] = []
        var validator = before.validator
        if case .changed(let issues, let new) = try await client.issues(
            in: name, updatedSince: earliest, validator: before.validator) {
            found = issues
            validator = new
        }
        let older = source.includesOlder && !before.hasReadOlder ? try await client.openIssues(in: name) : []

        var repository = repositories[name.identity] ?? Repository()
        // The list of open issues was read last.
        for issue in found + older where repository.issues[issue.id]?.issue != issue {
            repository.issues[issue.id] = GitHubIssueReading(issue, in: name)
        }
        repository.validator = validator
        repository.hasReadOlder = repository.hasReadOlder || source.includesOlder
        let latest = [found.map(\.updatedAt).max(), before.latestUpdate].compactMap(\.self).max()
        repository.latestUpdate = latest
        repositories[name.identity] = repository
        guard let latest, latest != before.latestUpdate else { return }
        progress.save(progress.load().merging([key: latest]) { $1 })
    }

    /// What was read of the repositories whose issues are wanted, the oldest issue first.
    func readings() -> [GitHubIssueReading] {
        sources.keys.flatMap { (repositories[$0]?.issues ?? [:]).values }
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
