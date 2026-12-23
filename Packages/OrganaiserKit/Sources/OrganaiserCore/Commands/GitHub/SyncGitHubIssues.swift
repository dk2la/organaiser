import Foundation

/// Reads the issues of the connected repositories and makes the Tasks follow them (see `GitHubIssueLink`). Nothing is
/// written to GitHub.
///
/// Like `RefreshGitHub` it asks GitHub while it prepares, and its changes are the work of the automatic Actor. It is a
/// command of its own, so that undoing what happened to Tasks does not touch the links to pull requests.
public struct SyncGitHubIssues: PreparedCommand {
    public static let name = "sync_github_issues"
    public static let automaticRule: AutomaticRule? = .gitHub
    public static let summary = """
        Read the issues of the repositories where set_issue_sync is on now, make Tasks of new ones and bring the \
        others up to date. Organaiser does this by itself about once a minute, so call it only to see a change at \
        once. Returns how many Tasks are new or changed, and for each repository when it was read and what went \
        wrong; hasMore says that there is more to do: call it again. Works only on the Mac.
        """

    /// How many Tasks one run changes at most, and about how much text it writes, so that one Activity log entry stays
    /// small enough to sync.
    static let mostTasks = 50
    static let mostText = 200_000
    /// How many issues one run reads the Comments of at most.
    static let mostCommentRequests = 30

    /// Whether the schedule decides what is read; otherwise somebody asked for it.
    var isScheduled = false
    var readings: [GitHubIssueReading]?
    var status: [GitHubRepositoryStatus] = []

    private enum CodingKeys: CodingKey {}

    public init() {}

    static var scheduled: SyncGitHubIssues {
        var sync = SyncGitHubIssues()
        sync.isScheduled = true
        return sync
    }

    public func prepared(in context: PreparationContext) async throws(CommandError) -> Self {
        guard let gitHub = context.gitHub else { throw .gitHub(.onlyOnMac) }
        guard context.canRunAutomaticRules else { throw .gitHub(.waitingForICloud) }
        let state = context.state
        let sources = state.issueSources
        var result = self
        result.readings = []
        guard !sources.isEmpty else { return result }
        _ = await gitHub.read(state.repositoriesToRead, issues: sources, isAsked: !isScheduled)
        let follower = GitHubIssueFollower(state)
        let waiting = await gitHub.issues.readings().filter { follower.needsComments($0) }
        await gitHub.readComments(on: Array(waiting.prefix(Self.mostCommentRequests)))
        result.readings = await gitHub.issues.readings()
        result.status = await gitHub.status(of: sources.map(\.repository).sorted { $0.identity < $1.identity })
        return result
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> GitHubIssueSync {
        guard let readings else { throw .gitHub(.onlyOnMac) }
        var follower = GitHubIssueFollower(context.state)
        var sync = GitHubIssueSync(repositories: status)
        let failed = Set(status.filter { $0.problem != nil }.map { $0.repository.lowercased() })
        for reading in readings {
            if follower.needsComments(reading) {
                // Those of a repository with a problem wait until it can be read again.
                sync.hasMore = sync.hasMore || !failed.contains(reading.repository.identity)
                continue
            }
            guard follower.hasRoom else {
                sync.hasMore = true
                break
            }
            follower.follow(reading, in: &context)
        }
        follower.setParents(in: &context)
        follower.closeRelatives(in: &context)
        sync.newTasks = follower.created.count
        sync.changedTasks = follower.changed.subtracting(follower.created).count
        sync.hasMore = sync.hasMore || !follower.hasRoom
        return sync
    }
}

/// How bringing the Tasks up to date with issues went.
public struct GitHubIssueSync: Hashable, Codable, Sendable {
    public var repositories: [GitHubRepositoryStatus]
    public var newTasks = 0
    public var changedTasks = 0
    /// Whether there is more to do; another run goes on.
    public var hasMore = false
}

extension CommandLayer {
    /// Brings the Tasks up to date with what is due to be read. Problems are kept by the `GitHubReader`.
    func followGitHubIssues(as actor: Actor) async {
        while !_Concurrency.Task.isCancelled {
            let sync = try? await execute(SyncGitHubIssues.scheduled, as: actor)
            guard sync?.hasMore == true else { return }
        }
    }
}
