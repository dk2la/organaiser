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
        isByCollaborator = pullRequest.isByCollaborator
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

/// Reads the pull requests of the connected repositories, for `RefreshGitHub`: only what changed, one repository after
/// another, each when it is due. It keeps the recent pull requests it read, so that one that names a Task is also
/// linked when the Task arrives later, by sync or because it was created afterwards.
///
/// Before anything else it asks which repository has the name now, so that nobody can put another one in its place.
public actor GitHubReader {
    /// How far back a repository is read when it is new to this device.
    static let firstPeriod: TimeInterval = 90 * 24 * 60 * 60
    /// How far back it is read again after a restart, for Tasks that arrive late.
    static let overlap: TimeInterval = 14 * 24 * 60 * 60

    struct Repository {
        var name: GitHubRepository
        /// GitHub's id of what has the name now; nil until it was asked.
        var gitHubID: Int?
        var idValidator: GitHubValidator?
        /// The name in `repositories` that the same repository is read under instead.
        var twin: String?
        var schedule = GitHubPollingSchedule()
        var validator: GitHubValidator?
        /// Read in this run of the app, by GitHub's id.
        var pullRequests: [Int: GitHubPullRequestReading] = [:]
        var latestUpdate: Date?
        var readAt: Date?
        var problem: Problem?
        /// Issues and their Comments can fail while pull requests are read: each waits for itself.
        var issues = Part()
        var comments = Part()
    }

    struct Part {
        var schedule = GitHubPollingSchedule()
        var problem: Problem?

        mutating func fail(with error: any Error, at now: Date) {
            schedule.pollFailed(with: error, at: now)
            problem = Problem(error)
        }
    }

    struct Problem {
        let message: String
        let needsToken: Bool

        init(_ error: any Error) {
            message = error.localizedDescription
            needsToken = switch error as? GitHubError {
            case .missingToken, .tokenRejected, .insufficientAccess: true
            default: false
            }
        }
    }

    /// Where the token of `client` is kept, for the settings.
    nonisolated let tokens: any GitHubTokenStore
    /// Reads issues, in the same rounds as the pull requests.
    nonisolated let issues: GitHubIssueReader
    /// Reads what the Status rules need beyond the pull requests.
    nonisolated let work: GitHubWorkReader
    /// What all of them ask GitHub through.
    nonisolated let meter: GitHubMeter
    private let progress: any GitHubProgressStore
    private let clock: any WallClock
    /// By `GitHubRepository.identity`.
    private(set) var repositories: [String: Repository] = [:]
    /// Those that are read at present.
    private(set) var wanted: Set<String> = []
    private var running: _Concurrency.Task<Void, Never>?
    private var subscribers: [UUID: AsyncStream<Void>.Continuation] = [:]

    public init(
        client: any GitHubClient, tokens: any GitHubTokenStore = InMemoryGitHubTokenStore(),
        progress: any GitHubProgressStore = InMemoryGitHubProgressStore(),
        clock: any WallClock = SystemWallClock()
    ) {
        meter = GitHubMeter(client: client, clock: clock)
        work = GitHubWorkReader(client: meter, clock: clock)
        self.tokens = tokens
        self.progress = progress
        issues = GitHubIssueReader(client: meter, progress: progress, clock: clock)
        self.clock = clock
    }

    // MARK: Reading

    /// Reads those of `targets` that are due, or with `isAsked` all that no rate limit forbids, and returns the recent
    /// pull requests of all of them, the latest update first. A repository that cannot be read keeps what is known.
    /// Of `sources` it also reads the issues, for `issues`.
    func read(
        _ targets: [GitHubTarget], issues sources: [GitHubIssueSource], isAsked: Bool
    ) async -> [GitHubPullRequestReading] {
        // One at a time: a second reader waits, and then finds little left to read.
        while let running { await running.value }
        await issues.want(sources)
        wanted = Set(targets.map(\.name.identity))
        for name in targets.map(\.name) where repositories[name.identity] == nil {
            repositories[name.identity] = Repository(name: name)
        }
        if isAsked { for identity in wanted { pollSoon(identity) } }
        // Those that waited longest first, in case not all can be read in one round.
        let due = targets.filter { repositories[$0.name.identity]?.schedule.isDue(at: clock.now) == true }
            .sorted { nextPoll(of: $0) < nextPoll(of: $1) }
        if !due.isEmpty {
            let reading = _Concurrency.Task { await self.readNow(due, isAsked: isAsked) }
            running = reading
            await withTaskCancellationHandler { await reading.value } onCancel: { reading.cancel() }
            running = nil
            for subscriber in subscribers.values { subscriber.yield() }
        }
        return targets.compactMap { repositories[$0.name.identity] }.filter { $0.twin == nil }
            .flatMap(\.pullRequests.values)
            .sorted { ($0.updatedAt, $0.itemID) > ($1.updatedAt, $1.itemID) }
    }

    private func nextPoll(of target: GitHubTarget) -> Date {
        repositories[target.name.identity]?.schedule.nextPoll ?? .distantPast
    }

    private func pollSoon(_ identity: String) {
        repositories[identity]?.schedule.pollSoon()
        repositories[identity]?.issues.schedule.pollSoon()
        repositories[identity]?.comments.schedule.pollSoon()
    }

    private func readNow(_ targets: [GitHubTarget], isAsked: Bool) async {
        for (index, target) in targets.enumerated() {
            if !isAsked { guard await meter.hasRoom else { return } }
            guard await read(target, before: targets[(index + 1)...]) else { return }
        }
    }

    /// Reads one repository. Returns whether to go on with the `others`: not when they would fail alike.
    private func read(_ target: GitHubTarget, before others: ArraySlice<GitHubTarget>) async -> Bool {
        var isReadingIssues = false
        do {
            guard try await identify(target) else { return true }
            try await readPullRequests(of: target.name)
            isReadingIssues = true
            try await readIssues(of: target.name)
            return true
        } catch is CancellationError {
            return false
        } catch {
            if isReadingIssues {
                repositories[target.name.identity]?.issues.fail(with: error, at: clock.now)
            } else {
                fail(target.name, with: error)
            }
            guard Self.concernsAll(error) else { return true }
            for other in others { fail(other.name, with: error) }
            return false
        }
    }

    /// Whether it is about the account or the network, so that the other repositories would fail alike.
    private static func concernsAll(_ error: any Error) -> Bool {
        switch error as? GitHubError {
        case .missingToken, .tokenRejected, .rateLimited, .unreachable, nil: true
        default: false
        }
    }

    /// Finds out which repository has the name now. Returns whether to read it here: not when it is the same as one
    /// that is read under another name.
    private func identify(_ target: GitHubTarget) async throws -> Bool {
        let identity = target.name.identity
        let answer = try await meter.repositoryID(
            of: target.name, validator: repositories[identity]?.idValidator)
        if case .changed(let id, let validator) = answer {
            if let known = repositories[identity]?.gitHubID, known != id {
                repositories[identity] = Repository(name: target.name)
                await issues.forget(target.name)
                await work.forget(target.name)
            }
            repositories[identity]?.gitHubID = id
            repositories[identity]?.idValidator = validator
        }
        guard let id = repositories[identity]?.gitHubID else { throw GitHubError.invalidResponse }
        guard !target.connections(to: id).isEmpty else { throw GitHubError.repositoryReplaced(target.name) }
        let twin = wanted.sorted().first { other in
            guard other != identity, let known = repositories[other] else { return false }
            return known.gitHubID == id && known.twin == nil && known.problem == nil && known.readAt != nil
        }
        repositories[identity]?.twin = twin
        guard twin != nil else { return true }
        repositories[identity]?.schedule.pollSucceeded(at: clock.now)
        repositories[identity]?.problem = nil
        return false
    }

    private func readIssues(of name: GitHubRepository) async throws {
        guard let known = repositories[name.identity], let id = known.gitHubID else { return }
        guard await issues.isWanted(name, id: id) else {
            repositories[name.identity]?.issues = Part()
            repositories[name.identity]?.comments = Part()
            return
        }
        guard known.issues.schedule.isDue(at: clock.now) else { return }
        try await issues.read(name, id: id)
        // The schedule of the repository decides when they are read next.
        repositories[name.identity]?.issues = Part()
    }

    /// Reads the Comments on the first `most` of these issues whose repository can be read. An error stops only the
    /// repository it is about. Returns whether more can be read at once.
    func readComments(on readings: [GitHubIssueReading], most: Int) async -> Bool {
        var asked = 0
        for reading in readings {
            guard asked < most else { break }
            let identity = reading.repository.identity
            guard canReadComments(of: reading.repository) else { continue }
            guard await meter.hasRoom else { return false }
            asked += 1
            do {
                try await issues.readComments(on: reading)
                repositories[identity]?.comments = Part()
            } catch is CancellationError {
                return false
            } catch {
                repositories[identity]?.comments.fail(with: error, at: clock.now)
                if Self.concernsAll(error) { return false }
            }
        }
        return true
    }

    /// Whether nothing keeps the Comments of the repository from being read now.
    func canReadComments(of name: GitHubRepository) -> Bool {
        guard let known = repositories[name.identity] else { return false }
        return known.problem == nil && known.issues.problem == nil && known.comments.schedule.isDue(at: clock.now)
    }

    private func readPullRequests(of name: GitHubRepository) async throws {
        guard let before = repositories[name.identity] else { return }
        let earliest = before.latestUpdate ?? firstDate(of: name)
        let answer = try await meter.pullRequests(in: name, updatedSince: earliest, validator: before.validator)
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
        repositories[name.identity]?.problem = Problem(error)
    }

    /// Reads what the Status rules need. Call it after `read`: a repository that could not be read then is left out.
    func readWork(for state: TrackerState, isAsked: Bool) async -> GitHubWork {
        let requests = state.gitHubWorkRequests(ids: ids).filter { request in
            let known = repositories[request.repository.identity]
            return known?.readAt != nil && known?.problem == nil && known?.twin == nil
        }
        let meter = meter
        return await work.read(requests, isAsked: isAsked) {
            if isAsked { return true }
            return await meter.hasRoom
        } isRelevant: { state.isRelevant($0) }
    }

    /// Call when the token was added, replaced or removed: what was refused may work now, and the other way round.
    public func tokenChanged() async {
        await work.tokenChanged()
        for identity in repositories.keys {
            pollSoon(identity)
            repositories[identity]?.validator = nil
            repositories[identity]?.idValidator = nil
        }
    }

    // MARK: Updates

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
