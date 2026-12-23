import Foundation
import OrganaiserCore

/// An open Task page over a real command layer with in-memory data.
@MainActor
struct TaskPageTestbed {
    let store = InMemoryTrackerStore()
    let calendar: InMemoryCalendarStore
    let commands: CommandLayer
    let model: TaskPageModel
    let id: OrganaiserCore.Task.ID
    /// The Activity log entries from before the page opened.
    private let entriesBefore: Int

    init(
        title: String = "Buy milk", description: String? = nil, projectKey: String? = nil,
        calendar: InMemoryCalendarStore = InMemoryCalendarStore()
    ) async throws {
        self.calendar = calendar
        commands = makeCommandLayer(store: store, calendar: calendar)
        if let projectKey {
            _ = try await commands.execute(CreateProject(name: "Project \(projectKey)", key: projectKey), as: .user)
        }
        let task = try await commands.execute(CreateTask(title: title, projectKey: projectKey), as: .user)
        if let description {
            _ = try await commands.execute(EditTask(task: task.id.uuidString, description: description), as: .user)
        }
        id = task.id
        entriesBefore = try await commands.execute(ListActivityLog(), as: .user).count
        model = TaskPageModel(commands: commands, taskID: id)
        await model.refresh()
    }

    func stored() async throws -> OrganaiserCore.Task {
        try await commands.execute(GetTask(task: id.uuidString), as: .user).task
    }

    /// The names of the user's commands since the page opened, oldest first.
    func changes() async throws -> [String] {
        let log = try await commands.execute(ListActivityLog(), as: .user)
        return log.dropLast(entriesBefore).filter { $0.actor == .user }.map(\.commandName).reversed()
    }

    /// What the timeline of the Task tells. In no order: the clock stands still.
    func timeline() async throws -> [String] {
        try await commands.execute(GetTask(task: id.uuidString), as: .user).timeline.items.map(\.text).sorted()
    }

    /// An Agent changes the Task and the page notices.
    func agentEdits(title: String? = nil, description: String? = nil) async throws {
        _ = try await commands.execute(
            EditTask(task: id.uuidString, title: title, description: description), as: .agent(name: "Claude"))
        await model.refresh()
    }
}
