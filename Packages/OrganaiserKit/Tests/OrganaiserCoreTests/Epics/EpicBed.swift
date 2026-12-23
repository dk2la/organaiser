import Foundation
import OrganaiserCore

/// Making epics and reading them back, as the user sees them.
extension CommandLayer {
    @discardableResult
    func epic(
        _ name: String, in projectKey: String = "ORG", state: EpicState? = nil, milestones: [String] = []
    ) async throws -> Epic {
        try await execute(
            CreateEpic(
                name: name, projectKey: projectKey, state: state,
                milestones: milestones.map { NewMilestone(name: $0) }),
            as: .user).epic
    }

    func epicDetails(_ epic: String, in projectKey: String? = nil) async throws -> EpicDetails {
        try await execute(GetEpic(epic: epic, projectKey: projectKey), as: .user)
    }

    /// The epics of all Projects in order, each with its milestones, e.g. "Launch: Alpha, Beta".
    func epicOutline(_ projectKey: String? = nil) async throws -> [String] {
        try await execute(ListEpics(projectKey: projectKey), as: .user).map { details in
            let milestones = details.milestones.map(\.milestone.name)
            return details.epic.name + (milestones.isEmpty ? "" : ": " + milestones.joined(separator: ", "))
        }
    }

    /// The epic and the milestone of a Task, e.g. "Launch / Beta"; "-" for none.
    func place(of task: String) async throws -> String {
        let details = try await execute(GetTask(task: task), as: .user)
        return "\(details.epic?.name ?? "-") / \(details.milestone?.name ?? "-")"
    }

    /// Projects ORG and WORK. ORG has the epics “Launch” (milestones “Alpha” and “Beta”) and “Polish” (“Beta” and
    /// “Final”), WORK has “Report” (“Draft”); ORG-1 is a Task without an epic.
    static func withEpics(_ commands: CommandLayer = makeCommandLayer()) async throws -> CommandLayer {
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        try await commands.epic("Launch", milestones: ["Alpha", "Beta"])
        try await commands.epic("Polish", milestones: ["Beta", "Final"])
        try await commands.epic("Report", in: "WORK", milestones: ["Draft"])
        _ = try await commands.execute(CreateTask(title: "Plan", projectKey: "ORG"), as: .user)
        return commands
    }
}

/// The message of the error `body` throws; nil when it throws none.
func message(of body: () async throws -> some Any) async -> String? {
    do {
        _ = try await body()
        return nil
    } catch {
        return error.localizedDescription
    }
}
