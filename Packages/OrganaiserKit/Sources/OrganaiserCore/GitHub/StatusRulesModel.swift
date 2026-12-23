import Foundation
import Observation

/// The Status rules of a Project for its settings: for every branch, and for each branch or pattern of their own.
@MainActor
@Observable
public final class StatusRulesModel {
    /// What the user chooses for one event.
    public enum Choice: Hashable, Sendable {
        /// What applies to every branch. Only for a branch or pattern.
        case asForEveryBranch
        case noAction
        case status(Status.ID)
    }

    /// For every branch first, then the most specific pattern first; one that was just added has no rule yet.
    public private(set) var branches: [BranchStatusRules] = []
    /// The Statuses to choose from, in board order.
    public private(set) var statuses: [Status] = []
    /// What the user types to add a branch or pattern.
    public var newBranch = ""
    /// Why the last change was not made, in user-facing English.
    public var errorMessage: String?

    private let commands: CommandLayer
    private let project: Project.ID
    /// Added here, and stored only with its first rule.
    private var added: [String] = []

    public init(commands: CommandLayer, project: Project.ID) {
        self.commands = commands
        self.project = project
    }

    // MARK: Showing

    /// Shows the rules and keeps them up to date until the calling task is canceled.
    public func follow() async {
        let changes = await commands.updates()
        await refresh()
        for await _ in changes { await refresh() }
    }

    public func refresh() async {
        guard let key = await projectKey(),
              let stored = try? await commands.execute(ListStatusRules(projectKey: key), as: .user),
              let everyBranch = stored.first else { return }
        added.removeAll { branch in stored.contains { $0.branch == branch } }
        statuses = (try? await commands.execute(ListStatuses(projectKey: key), as: .user)) ?? statuses
        branches = stored + added.map { branch in
            BranchStatusRules(branch: branch, outcomes: everyBranch.outcomes.map {
                BranchStatusRules.Outcome(event: $0.event, isOwn: false, status: $0.status)
            })
        }
    }

    public func choice(for event: StatusRuleEvent, on rules: BranchStatusRules) -> Choice {
        guard let outcome = rules[event], outcome.isOwn || rules.branch == nil else { return .asForEveryBranch }
        return outcome.status.map { .status($0.id) } ?? .noAction
    }

    // MARK: Changing

    public func choose(_ choice: Choice, for event: StatusRuleEvent, on rules: BranchStatusRules) async {
        await change { key in
            var command = SetStatusRule(projectKey: key, event: event, branch: rules.branch)
            switch choice {
            case .asForEveryBranch: break
            case .noAction: command.noAction = true
            case .status(let id): command.status = id.uuidString
            }
            // Without its last rule a branch would vanish while the user is still at it.
            if let branch = rules.branch, !self.added.contains(branch) { self.added.append(branch) }
            _ = try await self.commands.execute(command, as: .user)
        }
    }

    /// Adds the branch or pattern the user typed. Until a rule is chosen for it, it is only shown.
    public func addBranch() async {
        do {
            let branch = try SetStatusRule.validBranch(newBranch)
            if !branches.contains(where: { $0.branch == branch }) { added.append(branch) }
            newBranch = ""
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh()
    }

    public func remove(_ rules: BranchStatusRules) async {
        guard let branch = rules.branch else { return }
        added.removeAll { $0 == branch }
        guard rules.outcomes.contains(where: \.isOwn) else { return await refresh() }
        await change { key in
            _ = try await self.commands.execute(RemoveBranchStatusRules(projectKey: key, branch: branch), as: .user)
        }
    }

    private func change(_ change: (_ projectKey: String) async throws -> Void) async {
        guard let key = await projectKey() else { return }
        do {
            try await change(key)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh()
    }

    private func projectKey() async -> String? {
        try? await commands.execute(ListProjects(), as: .user).first { $0.id == project }?.key
    }
}
