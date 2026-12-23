import Foundation

/// A commit that names a Task after a magic word.
struct GitHubCommitReading: Hashable, Sendable {
    /// A pull request the commit came with.
    struct PullRequest: Hashable, Sendable {
        let itemID: String
        let isByCollaborator: Bool
        let mergedAt: Date?
    }

    let repository: GitHubRepository
    let commit: GitHubCommit
    let mentions: [TaskMention]
    var isOnDefaultBranch: Bool
    /// When it can have been pushed at the earliest: GitHub does not tell, but not before it was made, nor before the
    /// repository was read without it.
    let pushedAt: Date
    /// The same for the default branch.
    var reachedDefaultAt: Date?
    /// nil until GitHub was asked.
    var pullRequests: [PullRequest]?

    /// The first line of the message.
    var title: String { commit.message.split(whereSeparator: \.isNewline).first.map(String.init) ?? "" }
}

/// What the Status rules need to know beyond the list of pull requests.
struct GitHubWork: Sendable {
    var commits: [GitHubCommitReading] = []
    /// Whether open pull requests are ready for merge, by GitHub's id, for those that were asked about.
    var isReady: [String: Bool] = [:]
    var readAt = Date.distantPast
}

/// What to read of one repository.
struct GitHubWorkRequest: Sendable {
    let repository: GitHubRepository
    /// Since when commits count; nil when they are not linked.
    var commitsSince: Date?
    /// Open pull requests by number, with GitHub's id, to ask whether they are ready for merge.
    var pullRequests: [Int: String] = [:]
}

/// Reads what the list of pull requests does not say: commits, where linking them is switched on, and whether a pull
/// request is ready for merge, where a rule asks for that. Without either it makes no request.
///
/// It keeps the commits it read, like `GitHubReader` its pull requests, so that a Task that arrives later is linked
/// too.
actor GitHubWorkReader {
    /// How far back commits are read: one can be pushed long after it was made.
    static let period: TimeInterval = 30 * 24 * 60 * 60
    /// The most requests of a kind in one round; the rest follows in the next ones.
    static let mostRequests = 20

    private struct Repository {
        var schedule = GitHubPollingSchedule()
        var defaultValidator: GitHubValidator?
        var branchValidator: GitHubValidator?
        /// The commit each branch was read up to.
        var heads: [String: String] = [:]
        var onDefault: Set<String> = []
        /// Those that name a Task, by hash.
        var commits: [String: GitHubCommitReading] = [:]
        var commitsSince: Date?
        var readAt: Date?
        var error: (any Error)?
    }

    private let client: any GitHubClient
    private let clock: any WallClock
    private var repositories: [String: Repository] = [:]
    private var running: _Concurrency.Task<GitHubWork, Never>?

    init(client: any GitHubClient, clock: any WallClock) {
        self.client = client
        self.clock = clock
    }

    /// Reads what is due. `isRelevant` says whether more has to be known about a commit: only then GitHub is asked
    /// which pull requests it came with, and only then it is returned.
    func read(
        _ requests: [GitHubWorkRequest], isAsked: Bool, isRelevant: @escaping @Sendable (GitHubCommitReading) -> Bool
    ) async -> GitHubWork {
        while let running { _ = await running.value }
        let reading = _Concurrency.Task { await self.readNow(requests, isAsked: isAsked, isRelevant: isRelevant) }
        running = reading
        let work = await withTaskCancellationHandler { await reading.value } onCancel: { reading.cancel() }
        running = nil
        return work
    }

    /// Why reading it failed last; nil when it worked.
    func problem(of name: GitHubRepository) -> (error: any Error, nextTry: Date?)? {
        guard let known = repositories[name.identity], let error = known.error else { return nil }
        return (error, known.schedule.nextPoll)
    }

    /// See `GitHubReader.tokenChanged`.
    func tokenChanged() {
        for identity in repositories.keys { repositories[identity]?.schedule.pollSoon() }
    }

    private func readNow(
        _ requests: [GitHubWorkRequest], isAsked: Bool, isRelevant: @Sendable (GitHubCommitReading) -> Bool
    ) async -> GitHubWork {
        var work = GitHubWork(readAt: clock.now)
        for request in requests {
            let identity = request.repository.identity
            guard request.commitsSince != nil || !request.pullRequests.isEmpty else {
                repositories[identity] = nil
                continue
            }
            var known = repositories[identity] ?? Repository()
            if isAsked { known.schedule.pollSoon() }
            if known.schedule.isDue(at: clock.now) {
                do {
                    if let since = request.commitsSince {
                        try await readCommits(of: request.repository, since: since, into: &known)
                        try await lookUp(in: request.repository, isRelevant: isRelevant, known: &known)
                    }
                    for (number, itemID) in request.pullRequests.sorted(by: { $0.key > $1.key })
                        .prefix(Self.mostRequests) {
                        work.isReady[itemID] = try await isReady(number, in: request.repository)
                    }
                    known.schedule.pollSucceeded(at: clock.now)
                    known.error = nil
                } catch is CancellationError {
                    return GitHubWork()
                } catch {
                    known.schedule.pollFailed(with: error, at: clock.now)
                    known.error = error
                }
                repositories[identity] = known
            }
            guard request.commitsSince != nil else { continue }
            work.commits += known.commits.values.filter { $0.pullRequests != nil && isRelevant($0) }
                .sorted { ($0.commit.committedAt, $0.commit.sha) < ($1.commit.committedAt, $1.commit.sha) }
        }
        return work
    }

    /// nil while GitHub works it out. The answer to a conditional request may be "unchanged" although the checks ended
    /// meanwhile, so it always asks anew.
    private func isReady(_ number: Int, in name: GitHubRepository) async throws -> Bool? {
        guard case .changed(let pullRequest, _) = try await client.pullRequest(number, in: name, validator: nil),
              let state = pullRequest.mergeState, state != .unknown else { return nil }
        return state.isReadyForMerge
    }

    // MARK: Commits

    private func readCommits(of name: GitHubRepository, since: Date, into known: inout Repository) async throws {
        if known.commitsSince != since {
            known = Repository(schedule: known.schedule)
            known.commitsSince = since
        }
        let earliest = max(since, clock.now - Self.period)
        let onDefault = try await client.commits(
            in: name, on: nil, since: earliest, validator: known.defaultValidator)
        if case .changed(let commits, let validator) = onDefault {
            for commit in commits where known.onDefault.insert(commit.sha).inserted {
                add(commit, of: name, isOnDefaultBranch: true, to: &known)
            }
            known.defaultValidator = validator
        }
        if case .changed(let branches, let validator) = try await client.branches(
            in: name, validator: known.branchValidator) {
            let moved = branches.filter { known.heads[$0.name] != $0.sha }
            for branch in moved.prefix(Self.mostRequests) {
                if !known.onDefault.contains(branch.sha), case .changed(let commits, _) = try await client.commits(
                    in: name, on: branch.name, since: earliest, validator: nil) {
                    for commit in commits where !known.onDefault.contains(commit.sha) {
                        add(commit, of: name, isOnDefaultBranch: false, to: &known)
                    }
                }
                known.heads[branch.name] = branch.sha
            }
            // With branches left over the next round has to see the list again.
            known.branchValidator = moved.count > Self.mostRequests ? nil : validator
        }
        known.readAt = clock.now
    }

    private func add(
        _ commit: GitHubCommit, of name: GitHubRepository, isOnDefaultBranch: Bool, to known: inout Repository
    ) {
        let noticed = max(commit.committedAt, known.readAt ?? commit.committedAt)
        if var earlier = known.commits[commit.sha] {
            guard isOnDefaultBranch, !earlier.isOnDefaultBranch else { return }
            earlier.isOnDefaultBranch = true
            earlier.reachedDefaultAt = noticed
            // It may have come with a pull request that did not exist yet when it was pushed.
            earlier.pullRequests = nil
            known.commits[commit.sha] = earlier
            return
        }
        let mentions = TaskMention.mentions(inCommitMessage: commit.message)
        guard !mentions.isEmpty else { return }
        known.commits[commit.sha] = GitHubCommitReading(
            repository: name, commit: commit, mentions: mentions, isOnDefaultBranch: isOnDefaultBranch,
            pushedAt: noticed, reachedDefaultAt: isOnDefaultBranch ? noticed : nil)
    }

    /// Asks which pull requests the relevant commits came with. The message of a commit from somebody else's pull
    /// request was written by them, and must not change a Task.
    private func lookUp(
        in name: GitHubRepository, isRelevant: (GitHubCommitReading) -> Bool, known: inout Repository
    ) async throws {
        let open = known.commits.values.filter { $0.pullRequests == nil && isRelevant($0) }
            .sorted { $0.commit.committedAt > $1.commit.committedAt }
        for reading in open.prefix(Self.mostRequests) {
            let found = try await client.pullRequests(with: reading.commit.sha, in: name)
            known.commits[reading.commit.sha]?.pullRequests = found.map {
                GitHubCommitReading.PullRequest(
                    itemID: String($0.id), isByCollaborator: $0.authorAssociation.isCollaborator,
                    mergedAt: $0.mergedAt)
            }
        }
    }
}

extension GitHubReader {
    /// Reads what the Status rules need. Call it after `read`: a repository that could not be read then is left out.
    func readWork(for state: TrackerState, isAsked: Bool) async -> GitHubWork {
        var requests: [GitHubWorkRequest] = []
        for request in state.gitHubWorkRequests where problem(of: request.repository) == nil {
            requests.append(request)
        }
        return await work.read(requests, isAsked: isAsked) { state.isRelevant($0) }
    }
}

extension TrackerState {
    /// What to read of the connected repositories for the Status rules.
    var gitHubWorkRequests: [GitHubWorkRequest] {
        let connected = connectedRepositories(of: nil)
        let waiting = gitHubLinks.values.filter { link in
            guard link.kind.known == .pullRequest, link.isByCollaborator, !isRemoved(link),
                  [.open, .reviewRequested, .readyForMerge].contains(link.state.known),
                  [.closing, .notClosing].contains(link.mention.known),
                  let task = tasks[link.taskID], !task.isInTrash else { return false }
            return status(after: .readyForMerge, on: link.targetBranch, in: task.projectID) != nil
        }
        let byRepository = Dictionary(grouping: waiting) { $0.repository.lowercased() }
        return repositoriesToRead.map { name in
            let same = connected.filter { $0.gitHubRepository?.identity == name.identity }
            let numbers = (byRepository[name.identity] ?? []).compactMap { link in
                link.number.map { ($0, link.itemID) }
            }
            return GitHubWorkRequest(
                repository: name, commitsSince: same.compactMap(\.commitsSince).min(),
                pullRequests: Dictionary(numbers) { first, _ in first })
        }
    }

    /// Whether the commit names a Task that is here, and its link does not say everything yet.
    func isRelevant(_ reading: GitHubCommitReading) -> Bool {
        reading.mentions.contains { mention in
            guard let task = try? task(referencedBy: mention.key.description) else { return false }
            let id = GitHubLink.id(of: .commit, itemID: reading.commit.sha, task: task.id)
            return gitHubLinkRemovals[id] == nil && gitHubLinks[id]?.state.known != .merged
        }
    }
}
