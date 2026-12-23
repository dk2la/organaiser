import Foundation

/// Reads the connected repositories and links their pull requests to the Tasks they name.
///
/// GitHub is asked while the command prepares, so nothing waits for the network. Whoever runs it, what changes is the
/// work of the automatic Actor: the user or the Agent only asked to look.
public struct RefreshGitHub: PreparedCommand {
    public static let name = "refresh_github"
    public static let automaticRule: AutomaticRule? = .gitHub
    public static let summary = """
        Read the pull requests of all connected repositories now, and link them to the Tasks they name. Organaiser \
        does this by itself about once a minute, so call it only to see a change at once. A pull request is linked by \
        a Task key in its branch name or title, or after a word such as Fixes or Part of in its title or description, \
        and it moves the Task by the Status rules of its Project shortly after. Returns how many links are new, \
        changed or gone, and for each repository when it was read and what went wrong; hasMore says that there is \
        more to link: call it again. Works only on the Mac.
        """

    /// How many links one run changes at most, so that one Activity log entry stays small enough to sync.
    static let mostChanges = 100
    /// How many runs follow each other at once, whatever `hasMore` says; the next round goes on.
    static let mostRuns = 50

    /// Whether the schedule decides what is read; otherwise somebody asked for it.
    var isScheduled = false
    var pullRequests: [GitHubPullRequestReading]?
    var work = GitHubWork()
    var status: [GitHubRepositoryStatus] = []
    /// See `GitHubReader.ids`.
    var ids: [String: Int] = [:]

    private enum CodingKeys: CodingKey {}

    public init() {}

    /// What the poller runs.
    static var scheduled: RefreshGitHub {
        var refresh = RefreshGitHub()
        refresh.isScheduled = true
        return refresh
    }

    public func prepared(in context: PreparationContext) async throws(CommandError) -> Self {
        guard let gitHub = context.gitHub else { throw .gitHub(.onlyOnMac) }
        guard context.canRunAutomaticRules else { throw .gitHub(.waitingForICloud) }
        var result = self
        result.pullRequests = await gitHub.read(
            context.state.gitHubTargets, issues: context.state.issueSources, isAsked: !isScheduled)
        result.work = await gitHub.readWork(for: context.state, isAsked: !isScheduled)
        result.ids = await gitHub.ids
        var seen: Set<GitHubRepositoryStatus> = []
        result.status = await gitHub.status(of: context.state.connectedRepositories(of: nil))
            .filter { seen.insert($0).inserted }
        return result
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> GitHubRefresh {
        guard let pullRequests else { throw .gitHub(.onlyOnMac) }
        context.state.noteRepositoryIDs(ids)
        var linker = GitHubLinker(context.state, ids: ids)
        // A repository may have been disconnected while GitHub was asked.
        let connected = Set(context.state.gitHubTargets.map(\.name.identity))
        var refresh = GitHubRefresh(repositories: status)
        // Each once: read twice, its links would go back and forth between the two versions for ever.
        var linked: Set<String> = []
        for pullRequest in pullRequests where connected.contains(pullRequest.repository.identity)
            && linked.insert(pullRequest.itemID).inserted {
            guard linker.changed < Self.mostChanges else {
                refresh.hasMore = true
                break
            }
            linker.link(pullRequest)
        }
        linker.note(work)
        if !refresh.hasMore { refresh.hasMore = !linker.link(work.commits) }
        if !refresh.hasMore { linker.settleNewsWithoutEffect() }
        // Left alone when nothing changed: then the command layer has nothing to compare.
        if linker.changed > 0 || linker.hasSettled { context.state = linker.state }
        refresh.changedLinks = linker.changed
        return refresh
    }
}

/// How a refresh went.
public struct GitHubRefresh: Hashable, Codable, Sendable {
    public var repositories: [GitHubRepositoryStatus]
    /// How many links are new, changed or gone.
    public var changedLinks = 0
    /// Whether there is more to link; another refresh goes on.
    public var hasMore = false
}

/// Why GitHub cannot be read here at all.
public enum GitHubUnavailable: Hashable, Sendable {
    /// Only the Mac app reads GitHub.
    case onlyOnMac
    /// This Mac does not have everything from iCloud yet, and could link what the user removed on another device.
    case waitingForICloud

    var message: String {
        switch self {
        case .onlyOnMac: "Only the Mac app reads GitHub. What it finds arrives here through iCloud."
        case .waitingForICloud: "GitHub is read once this Mac has fetched everything from iCloud."
        }
    }
}

extension CommandLayer {
    /// Reads GitHub and links everything there is to link.
    func refreshGitHub(_ refresh: RefreshGitHub, as actor: Actor) async throws(CommandError) {
        var refresh = refresh
        for _ in 0..<RefreshGitHub.mostRuns where !_Concurrency.Task.isCancelled {
            guard try await execute(refresh, as: actor).hasMore else { return }
            // What was read just now is not asked for again.
            refresh = .scheduled
        }
    }
}

/// Brings the links in line with pull requests as they were read. Linking the same again changes nothing.
struct GitHubLinker {
    var state: TrackerState
    /// How many links changed.
    var changed = 0
    /// Whether news were noted that move no Task.
    var hasSettled = false
    /// Since when each repository is connected, by `GitHubRepository.identity`.
    let connectedAt: [String: Date]
    private let linksByItem: [String: [GitHubLink.ID]]
    /// Every prefix a Task key has or had; saves looking up words such as `UTF-8`.
    private let prefixes: Set<String>
    private var tasksByKey: [String: Task.ID?] = [:]

    /// `ids` are those of the repositories that were read, by `GitHubRepository.identity`.
    init(_ state: TrackerState, ids: [String: Int]) {
        self.state = state
        connectedAt = Dictionary(
            state.gitHubTargets.flatMap { target in
                let identity = target.name.identity
                return target.connections(to: ids[identity]).map { (identity, $0.connectedAt) }
            },
            uniquingKeysWith: min)
        linksByItem = Dictionary(grouping: state.gitHubLinks.values, by: \.itemID).mapValues { $0.map(\.id) }
        prefixes = Set(state.tasks.values.lazy.flatMap { [$0.key] + ($0.aliases ?? []) }.map { $0.prefix.uppercased() })
    }

    mutating func link(_ pullRequest: GitHubPullRequestReading) {
        let mentions = mentionedTasks(pullRequest.mentions)
        let known = linksByItem[pullRequest.itemID] ?? []
        for id in known {
            guard let link = state.gitHubLinks[id], pullRequest.updatedAt >= link.updatedAt else { continue }
            guard let mention = mentions[link.taskID] else {
                // Once linked it stays, also when the text no longer names the Task.
                follow(pullRequest, link: link, mention: nil)
                continue
            }
            if let mention = GitHubLink.Mention(mention.kind) {
                follow(pullRequest, link: link, mention: mention)
            } else {
                state.gitHubLinks[id] = nil
                changed += 1
            }
        }
        for (task, mention) in mentions.sorted(by: { $0.key.uuidString < $1.key.uuidString }) {
            guard let mention = GitHubLink.Mention(mention.kind) else { continue }
            let link = GitHubLink(pullRequest, task: task, mention: mention)
            guard state.gitHubLinks[link.id] == nil, !state.isRemoved(link) else { continue }
            add(link)
        }
    }

    private mutating func follow(
        _ pullRequest: GitHubPullRequestReading, link: GitHubLink, mention: GitHubLink.Mention?
    ) {
        var updated = link
        updated.follow(pullRequest)
        if let mention { updated.mention = Choice(mention) }
        // GitHub's time alone is no news: every comment changes it.
        var comparable = updated
        comparable.updatedAt = link.updatedAt
        guard comparable != link else { return }
        state.gitHubLinks[link.id] = updated
        changed += 1
    }

    /// The Tasks that are here and not in Trash, with the mention that decides for each: a Task can be named by its
    /// current and by an earlier Task key.
    mutating func mentionedTasks(_ mentions: [TaskMention]) -> [Task.ID: TaskMention] {
        var byTask: [Task.ID: [TaskMention]] = [:]
        for mention in mentions where prefixes.contains(mention.key.prefix.uppercased()) {
            if let task = task(withKey: mention.key) { byTask[task, default: []].append(mention) }
        }
        return byTask.compactMapValues(TaskMention.deciding(among:))
    }

    private mutating func task(withKey key: TaskKey) -> Task.ID? {
        let name = key.description.uppercased()
        if let known = tasksByKey[name] { return known }
        let found = try? state.task(referencedBy: name).id
        tasksByKey[name] = .some(found)
        return found
    }
}

extension GitHubLink.Mention {
    /// nil when the mention prevents the link.
    init?(_ kind: TaskMention.Kind) {
        switch kind {
        case .closing: self = .closing
        case .notClosing: self = .notClosing
        case .relation: self = .relation
        case .skip: return nil
        }
    }
}
