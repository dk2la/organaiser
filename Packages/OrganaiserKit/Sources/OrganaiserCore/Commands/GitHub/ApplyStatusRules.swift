import Foundation

/// The Tasks that a Status rule moves now. The app asks this after every refresh from GitHub.
struct ListDueStatusRules: Query {
    static let name = "list_due_status_rules"

    func execute(in context: inout CommandContext) -> [Task.ID] {
        GitHubTransitions(context.state).all().filter { $0.move != nil }.map(\.task)
    }
}

/// Moves one Task to where the Status rules put it after the latest news from GitHub. It is always the work of the
/// automatic Actor and an Activity log entry of its own, so that each move can be undone by itself.
struct ApplyStatusRules: Command {
    static let name = "apply_status_rules"
    static let automaticRule: AutomaticRule? = .gitHub

    var task: Task.ID

    /// Returns the Task, or nil when there was nothing to do any more.
    func execute(in context: inout CommandContext) throws(CommandError) -> Task? {
        guard let transition = GitHubTransitions(context.state).transition(of: task), let move = transition.move
        else { return nil }
        let moved = try context.updateTask(task.uuidString, fields: TaskFields(status: move.status.uuidString))
        context.state.markApplied(transition)
        context.entryID = move.entryID
        return moved
    }
}

extension CommandLayer {
    /// Moves the Tasks that GitHub has news about. Call it after a refresh that has nothing more to link.
    ///
    /// `sync` fetches from iCloud. It runs only when something is due, so that a Mac does not repeat what another one
    /// did a moment ago, nor overrule what the user did since on another device.
    func applyStatusRules(sync: @Sendable () async -> Void = {}) async throws(CommandError) {
        let gitHub = Actor.automatic(rule: .gitHub)
        guard !(try await execute(ListDueStatusRules(), as: gitHub)).isEmpty else { return }
        await sync()
        for task in try await execute(ListDueStatusRules(), as: gitHub) {
            _ = try await execute(ApplyStatusRules(task: task), as: gitHub)
        }
    }
}
