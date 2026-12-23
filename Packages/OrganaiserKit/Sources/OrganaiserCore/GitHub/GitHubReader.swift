import Foundation

/// What Organaiser keeps of a pull request it read: what a link shows, and the Task keys it names. Not its text.
struct GitHubPullRequestReading: Hashable, Sendable {
    let repository: GitHubRepository
    let itemID: String
    let number: Int
    let title: String
    let address: URL
    let branch: String
    let targetBranch: String
    let state: GitHubLink.State
    let isDraft: Bool
    let isByCollaborator: Bool
    let createdAt: Date
    let updatedAt: Date
    let mergedAt: Date?
    let closedAt: Date?
    let mentions: [TaskMention]

    init(_ pullRequest: GitHubPullRequest, in repository: GitHubRepository) {
        self.repository = repository
        itemID = String(pullRequest.id)
        number = pullRequest.number
        title = pullRequest.title
        address = pullRequest.address
        branch = pullRequest.branch
        targetBranch = pullRequest.targetBranch
        state = GitHubLink.State(of: pullRequest)
        isDraft = pullRequest.isDraft
        isByCollaborator = pullRequest.authorAssociation.isCollaborator
        createdAt = pullRequest.createdAt
        updatedAt = pullRequest.updatedAt
        mergedAt = pullRequest.mergedAt
        closedAt = pullRequest.closedAt
        mentions = TaskMention.mentions(
            inPullRequestWithBranch: pullRequest.branch, title: pullRequest.title, description: pullRequest.body)
    }
}

extension GitHubLink.State {
    init(of pullRequest: GitHubPullRequest) {
        self = switch pullRequest.state {
        case .merged: .merged
        case .closed: .closed
        case .open where pullRequest.isDraft: .draft
        case .open where pullRequest.mergeState?.isReadyForMerge == true: .readyForMerge
        case .open where pullRequest.isReviewRequested: .reviewRequested
        case .open: .open
        }
    }
}

/// How reading a repository goes, for the settings of its Project. It stays on the Mac that reads.
public struct GitHubRepositoryStatus: Hashable, Codable, Sendable {
    /// The repository as `owner/name`.
    public var repository: String
    /// When it was last read without an error, also when nothing had changed.
    public var readAt: Date?
    /// Why the last try failed, in words for the user; nil when it worked.
    public var problem: String?
    /// Whether a new token would help.
    public var needsToken: Bool
    /// When it is tried again, after a problem.
    public var nextTry: Date?
}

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

/// Reads the pull requests of the connected repositories, for `RefreshGitHub`: only what changed, one repository after
/// another, each when it is due. It keeps the recent pull requests it read, so that one that names a Task is also
/// linked when the Task arrives later, by sync or because it was created afterwards.
public actor GitHubReader {
    /// How far back a repository is read when it is new to this device.
    static let firstPeriod: TimeInterval = 90 * 24 * 60 * 60
    /// How far back it is read again after a restart, for Tasks that arrive late.
    static let overlap: TimeInterval = 14 * 24 * 60 * 60

    private struct Repository {
        var name: GitHubRepository
        var schedule = GitHubPollingSchedule()
        var validator: GitHubValidator?
        /// Read in this run of the app, by GitHub's id.
        var pullRequests: [Int: GitHubPullRequestReading] = [:]
        var latestUpdate: Date?
        var readAt: Date?
        var problem: (message: String, needsToken: Bool)?
    }

    /// Where the token of `client` is kept, for the settings.
    nonisolated let tokens: any GitHubTokenStore
    /// Reads issues, in the same rounds as the pull requests.
    nonisolated let issues: GitHubIssueReader
    /// Reads what the Status rules need beyond the pull requests.
    nonisolated let work: GitHubWorkReader
    private let client: any GitHubClient
    private let progress: any GitHubProgressStore
    private let clock: any WallClock
    /// By `GitHubRepository.identity`.
    private var repositories: [String: Repository] = [:]
    private var running: _Concurrency.Task<Void, Never>?
    private var subscribers: [UUID: AsyncStream<Void>.Continuation] = [:]

    public init(
        client: any GitHubClient, tokens: any GitHubTokenStore = InMemoryGitHubTokenStore(),
        progress: any GitHubProgressStore = InMemoryGitHubProgressStore(),
        clock: any WallClock = SystemWallClock()
    ) {
        self.client = client
        work = GitHubWorkReader(client: client, clock: clock)
        self.tokens = tokens
        self.progress = progress
        issues = GitHubIssueReader(client: client, progress: progress)
        self.clock = clock
    }

    // MARK: Reading

    /// Reads those of `names` that are due, or with `isAsked` all that no rate limit forbids, and returns the recent
    /// pull requests of all of them, the latest update first. A repository that cannot be read keeps what is known.
    /// Of `sources` it also reads the issues, for `issues`.
    func read(
        _ names: [GitHubRepository], issues sources: [GitHubIssueSource], isAsked: Bool
    ) async -> [GitHubPullRequestReading] {
        // One at a time: a second reader waits, and then finds little left to read.
        while let running { await running.value }
        await issues.want(sources)
        for name in names where repositories[name.identity] == nil {
            repositories[name.identity] = Repository(name: name)
        }
        if isAsked { for name in names { repositories[name.identity]?.schedule.pollSoon() } }
        let due = names.filter { repositories[$0.identity]?.schedule.isDue(at: clock.now) == true }
        if !due.isEmpty {
            let reading = _Concurrency.Task { await self.readNow(due) }
            running = reading
            await withTaskCancellationHandler { await reading.value } onCancel: { reading.cancel() }
            running = nil
            for subscriber in subscribers.values { subscriber.yield() }
        }
        return names.flatMap { (repositories[$0.identity]?.pullRequests ?? [:]).values }
            .sorted { ($0.updatedAt, $0.itemID) > ($1.updatedAt, $1.itemID) }
    }

    private func readNow(_ names: [GitHubRepository]) async {
        for (index, name) in names.enumerated() {
            do {
                try await readPullRequests(of: name)
                try await issues.read(name)
            } catch is CancellationError {
                return
            } catch {
                // These are about the account or the network, so the others would fail alike.
                let concernsAll = switch error as? GitHubError {
                case .missingToken, .tokenRejected, .rateLimited, .unreachable, nil: true
                default: false
                }
                for failed in concernsAll ? names[index...] : [name] { fail(failed, with: error) }
                if concernsAll { return }
            }
        }
    }

    /// Reads the Comments on these issues, unless their repository could not be read. It stops at the first error.
    func readComments(on readings: [GitHubIssueReading]) async {
        for reading in readings where repositories[reading.repository.identity]?.problem == nil {
            do {
                try await issues.readComments(on: reading)
            } catch is CancellationError {
                return
            } catch {
                fail(reading.repository, with: error)
                return
            }
        }
    }

    private func readPullRequests(of name: GitHubRepository) async throws {
        guard let before = repositories[name.identity] else { return }
        let earliest = before.latestUpdate ?? firstDate(of: name)
        let answer = try await client.pullRequests(in: name, updatedSince: earliest, validator: before.validator)
        guard var repository = repositories[name.identity] else { return }
        if case .changed(let found, let validator) = answer {
            repository.validator = validator
            for pullRequest in found {
                repository.pullRequests[pullRequest.id] = GitHubPullRequestReading(pullRequest, in: name)
            }
            let cutOff = min(clock.now - Self.firstPeriod, earliest)
            repository.pullRequests = repository.pullRequests.filter { $0.value.updatedAt >= cutOff }
            repository.latestUpdate = max(found.map(\.updatedAt).max() ?? earliest, earliest)
        }
        repository.schedule.pollSucceeded(at: clock.now)
        repository.readAt = clock.now
        repository.problem = nil
        repositories[name.identity] = repository
        guard let latest = repository.latestUpdate, latest != before.latestUpdate else { return }
        progress.save(progress.load().merging([name.identity: latest]) { $1 })
    }

    private func firstDate(of name: GitHubRepository) -> Date {
        progress.load()[name.identity].map { min($0, clock.now) - Self.overlap } ?? clock.now - Self.firstPeriod
    }

    private func fail(_ name: GitHubRepository, with error: any Error) {
        repositories[name.identity]?.schedule.pollFailed(with: error, at: clock.now)
        repositories[name.identity]?.problem = (error.localizedDescription, Self.needsToken(error))
    }

    private static func needsToken(_ error: any Error) -> Bool {
        switch error as? GitHubError {
        case .missingToken, .tokenRejected, .insufficientAccess: true
        default: false
        }
    }

    /// Call when the token was added, replaced or removed: what was refused may work now, and the other way round.
    public func tokenChanged() async {
        await work.tokenChanged()
        for identity in repositories.keys {
            repositories[identity]?.schedule.pollSoon()
            repositories[identity]?.validator = nil
        }
    }

    // MARK: Status

    /// Why the pull requests of the repository could not be read last; nil when that worked.
    func problem(of name: GitHubRepository) -> String? { repositories[name.identity]?.problem?.message }

    func status(of names: [GitHubRepository]) async -> [GitHubRepositoryStatus] {
        var result: [GitHubRepositoryStatus] = []
        for name in names {
            let other = await work.problem(of: name)
            let known = repositories[name.identity]
            var status = GitHubRepositoryStatus(
                repository: name.description, readAt: known?.readAt, problem: known?.problem?.message,
                needsToken: known?.problem?.needsToken ?? false,
                nextTry: known?.problem == nil ? nil : known?.schedule.nextPoll)
            if status.problem == nil, let other {
                status.problem = other.error.localizedDescription
                status.needsToken = Self.needsToken(other.error)
                status.nextTry = other.nextTry
            }
            result.append(status)
        }
        return result
    }

    /// Yields after every time something was read or could not be.
    public func updates() -> AsyncStream<Void> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        continuation.onTermination = { [weak self] _ in _Concurrency.Task { await self?.unsubscribe(id) } }
        subscribers[id] = continuation
        return stream
    }

    private func unsubscribe(_ id: UUID) { subscribers[id] = nil }
}
