import Foundation
import OrganaiserCore
import Testing

/// Project WORK with the Tasks WORK-1 to WORK-3, connected to a made-up repository. No network.
struct GitHubBed {
    static let repository = GitHubRepository(owner: "dk2la", name: "organaiser")

    let clock = FixedWallClock(now: Date(timeIntervalSince1970: 1_800_000_000))
    let gitHub = FakeGitHubClient()
    let store: InMemoryTrackerStore
    let reader: GitHubReader
    let commands: CommandLayer

    init(
        records: [TrackerRecord]? = nil, isSyncing: Bool = false, connected: Bool = true,
        tokens: any GitHubTokenStore = InMemoryGitHubTokenStore(),
        progress: any GitHubProgressStore = InMemoryGitHubProgressStore()
    ) async throws {
        store = InMemoryTrackerStore(records: records ?? [], isSyncing: isSyncing)
        reader = GitHubReader(client: gitHub, tokens: tokens, progress: progress, clock: clock)
        commands = CommandLayer(store: store, clock: clock, gitHub: reader)
        await gitHub.set([GitHubPullRequest](), in: Self.repository)
        guard records == nil else { return }
        _ = try await commands.execute(
            CreateProject(name: "Work", key: "WORK", starterTasks: ["One", "Two", "Three"]), as: .user)
        if connected {
            _ = try await commands.execute(
                ConnectRepository(projectKey: "WORK", repository: "dk2la/organaiser"), as: .user)
        }
    }

    /// Puts these pull requests on GitHub, a moment later than what was there.
    func set(_ pullRequests: GitHubPullRequest...) async {
        await gitHub.set(pullRequests, in: Self.repository)
    }

    @discardableResult
    func refresh(as actor: Actor = .user) async throws -> GitHubRefresh {
        clock.advance(by: 60)
        return try await commands.execute(RefreshGitHub(), as: actor)
    }

    func links(_ task: String) async throws -> [GitHubLink] {
        try await commands.execute(ListGitHubLinks(task: task), as: .user)
    }

    /// The numbers of the pull requests linked to a Task.
    func numbers(_ task: String) async throws -> [Int?] { try await links(task).map(\.number) }

    func log() async throws -> [ActivityEntry] { try await commands.execute(ListActivityLog(), as: .user) }

    func undoLast() async throws {
        try await commands.execute(UndoChange(entryID: try #require(try await log().first).id), as: .user)
    }

    /// A pull request updated `minute` minutes after the start.
    func pullRequest(
        _ number: Int, title: String = "Change", branch: String = "change", body: String = "",
        state: GitHubPullRequest.State = .open, isDraft: Bool = false, isReviewRequested: Bool = false,
        minute: Double = 0, into target: String = "develop", by author: GitHubAuthorAssociation = .owner
    ) throws -> GitHubPullRequest {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let updated = start + minute * 60
        return GitHubPullRequest(
            id: 1000 + number, number: number, title: title, body: body,
            address: try #require(URL(string: "https://github.com/dk2la/organaiser/pull/\(number)")),
            branch: branch, targetBranch: target, state: state, isDraft: isDraft,
            isReviewRequested: isReviewRequested, createdAt: start, updatedAt: updated,
            mergedAt: state == .merged ? updated : nil, closedAt: state == .open ? nil : updated,
            authorAssociation: author)
    }
}
