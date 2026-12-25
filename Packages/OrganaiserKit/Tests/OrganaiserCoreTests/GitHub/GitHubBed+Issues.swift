import Foundation
@testable import OrganaiserCore
import Testing

/// Issues of the made-up repository; those of its Project WORK become Tasks from WORK-4 on.
extension GitHubBed {
    static let start = Date(timeIntervalSince1970: 1_800_000_000)

    /// The Project WORK takes the issues.
    static func withIssues(
        includesOlder: Bool = false, progress: any GitHubProgressStore = InMemoryGitHubProgressStore()
    ) async throws -> GitHubBed {
        let bed = try await GitHubBed(progress: progress)
        await bed.set([GitHubIssue]())
        try await bed.switchIssues(true, includesOlder: includesOlder)
        return bed
    }

    @discardableResult
    func switchIssues(
        _ isOn: Bool, includesOlder: Bool? = nil, project: String = "WORK", repository: String = "dk2la/organaiser"
    ) async throws -> ConnectedRepository {
        try await commands.execute(
            SetIssueSync(projectKey: project, repository: repository, isOn: isOn, includesOlder: includesOlder),
            as: .user)
    }

    func set(_ issues: GitHubIssue...) async { await set(issues) }

    func set(_ issues: [GitHubIssue], in repository: GitHubRepository = Self.repository) async {
        await gitHub.set(issues, in: repository)
    }

    /// Reads the issues once.
    @discardableResult
    func sync() async throws -> GitHubIssueSync {
        clock.advance(by: 60)
        return try await commands.execute(SyncGitHubIssues(), as: .user)
    }

    func details(_ task: String) async throws -> TaskDetails {
        try await commands.execute(GetTask(task: task), as: .user)
    }

    /// The keys and titles of all Tasks that came from GitHub, by key.
    func taken() async throws -> [String] {
        try await commands.execute(ListTasks(), as: .user).groups.flatMap(\.tasks)
            .filter { !["One", "Two", "Three"].contains($0.title) }
            .sorted { $0.key.number < $1.key.number }.map { "\($0.key) \($0.title)" }
    }

    func run(_ command: some Command) async throws { _ = try await commands.execute(command, as: .user) }

    /// An issue made and updated so many minutes after the start.
    func issue(
        _ number: Int, _ title: String = "Bug", body: String = "", state: GitHubIssue.State = .open,
        labels: [String] = [], parent: GitHubIssuePlace? = nil, comments: Int = 0, made: Double = 1,
        minute: Double = 1, repository: GitHubRepository = Self.repository
    ) throws -> GitHubIssue {
        GitHubIssue(
            id: (repository == Self.repository ? 5_000 : 9_000) + number, number: number, title: title, body: body,
            address: try #require(URL(string: "https://github.com/\(repository)/issues/\(number)")), state: state,
            labels: labels.map { GitHubLabel(name: $0, color: "d73a4a") }, parent: parent, commentCount: comments,
            createdAt: Self.start + made * 60, updatedAt: Self.start + minute * 60,
            closedAt: state == .open ? nil : Self.start + minute * 60)
    }

    func comment(
        _ id: Int, _ body: String, by author: String? = "octocat", minute: Double = 1
    ) throws -> GitHubComment {
        GitHubComment(
            id: id, body: body, author: author,
            address: try #require(URL(string: "https://github.com/dk2la/organaiser/issues/1#c\(id)")),
            createdAt: Self.start + 60, updatedAt: Self.start + minute * 60)
    }
}
