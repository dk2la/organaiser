/// What the menus of a Task's properties offer.
extension CommandLayer {
    /// The labels a Task of the Project can have, its own and the shared ones; without a Project only the shared ones.
    func labels(forTasksIn project: Project?) async throws(CommandError) -> [TaskLabel] {
        try await execute(ListLabels(projectKey: project?.key), as: .user)
            .filter { $0.projectID == nil || $0.projectID == project?.id }
    }

    /// The Agents Organaiser knows.
    func agents() async throws(CommandError) -> [String] {
        try await execute(ListAgentNames(), as: .user)
    }

    /// The epics of the Project, closed ones too; none without a Project.
    func epics(of project: Project?) async throws(CommandError) -> [EpicSummary] {
        guard let project else { return [] }
        return try await execute(ListEpics(projectKey: project.key), as: .user).map { EpicSummary($0.epic) }
    }

    /// The sprints of the Project by number, past ones too; none while it does not use sprints.
    func sprints(of project: Project?) async throws(CommandError) -> [Sprint] {
        guard let project else { return [] }
        let result = try await execute(ListSprints(projectKey: project.key), as: .user)
        return result.settings?.isOn == true ? result.sprints.map(\.sprint) : []
    }

    /// The milestones of all epics of the Project.
    func milestones(of project: Project?) async throws(CommandError) -> [MilestoneSummary] {
        guard let project else { return [] }
        return try await execute(ListEpics(projectKey: project.key), as: .user)
            .flatMap { $0.milestones.map { MilestoneSummary($0.milestone) } }
    }
}

/// The names of the Agents, by name. `ListTaskProperties` has them too, with the values of every other property.
/// Not in `CommandCatalog`: it is only for the menus.
private struct ListAgentNames: Query {
    static let name = "list_agent_names"

    func execute(in context: inout CommandContext) -> [String] {
        context.derived?.agentNames(in: context.state) ?? context.state.agentNames
    }
}
