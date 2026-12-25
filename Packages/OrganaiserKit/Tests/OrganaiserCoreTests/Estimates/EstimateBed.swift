import Foundation
import OrganaiserCore

/// Trackers with estimates, on the Projects ORG and WORK of `SubtaskBed`. Estimates are on only where a test says so.
extension SubtaskBed {
    func settings(_ settings: SetProjectSettings) async throws { try await run(settings) }

    /// Switches estimates on in the Project.
    func useEstimates(_ projectKey: String = "ORG", _ scale: EstimateScale = .fibonacci) async throws {
        try await run(SetProjectSettings(projectKey: projectKey, usesEstimates: true, estimateScale: scale))
    }

    /// Creates a Task with an estimate; its Task key is the next one of the Project.
    func task(
        _ title: String, in project: String? = "ORG", estimate: Int? = nil, category: StatusCategory? = nil,
        parent: String? = nil, epic: String? = nil
    ) async throws {
        try await create(NewTask(title: title, fields: TaskFields(
            projectKey: project, category: category, estimate: estimate, epic: epic, parent: parent)))
    }

    func estimate(_ task: String, _ points: Int) async throws {
        try await update(TaskUpdate(task: task, fields: TaskFields(estimate: points)))
    }

    /// The name of the Task's estimate, as a screen shows it.
    func estimate(of task: String) async throws -> String? { try await details(task).estimate?.name }

    func view(_ query: ViewQuery = ViewQuery()) async throws -> ViewResult {
        try await commands.execute(ListTasks(query), as: .user)
    }

    func titles(where condition: TaskCondition) async throws -> [String] {
        try await view(ViewQuery(filter: TaskFilter(conditions: [condition]), closed: .all))
            .groups.flatMap(\.tasks).map(\.title)
    }
}
