import Foundation
@testable import OrganaiserCore

/// `GitHubBed` as the Mac app uses it: every round reads GitHub and then follows the Status rules.
extension GitHubBed {
    /// The next round, a minute later.
    func poll() async throws {
        try await refresh()
        try await commands.applyStatusRules()
    }

    /// Puts these pull requests on GitHub, updated now, and polls.
    func poll(_ pullRequests: GitHubPullRequest...) async throws {
        clock.advance(by: 60)
        let now = clock.now
        await gitHub.set(pullRequests.map { pullRequest in
            var pullRequest = pullRequest
            pullRequest.updatedAt = now
            if pullRequest.state == .merged { pullRequest.mergedAt = now }
            if pullRequest.state != .open { pullRequest.closedAt = now }
            return pullRequest
        }, in: Self.repository)
        try await poll()
    }

    func status(_ task: String) async throws -> String {
        try await commands.execute(GetTask(task: task), as: .user).status.name
    }

    func move(_ task: String, to status: String) async throws {
        clock.advance(by: 60)
        _ = try await commands.execute(
            UpdateTasks([TaskUpdate(task: task, fields: TaskFields(status: status))]), as: .user)
    }

    func addStatus(_ name: String, in category: StatusCategory = .started) async throws -> Status {
        try await commands.execute(CreateStatus(name: name, category: category, projectKey: "WORK"), as: .user)
    }

    func setRule(_ event: StatusRuleEvent, on branch: String? = nil, to status: String?) async throws {
        _ = try await commands.execute(
            SetStatusRule(projectKey: "WORK", event: event, branch: branch, status: status, noAction: status == nil),
            as: .user)
    }

    /// How many entries the Status rules made.
    func moves() async throws -> [ActivityEntry] {
        try await log().filter { $0.commandName == "apply_status_rules" }
    }
}
