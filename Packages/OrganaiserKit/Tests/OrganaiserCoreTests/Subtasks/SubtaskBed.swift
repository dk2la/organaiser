import Foundation
import OrganaiserCore
import Testing

/// A Tracker with the Projects ORG and WORK, to build trees of Tasks in. A second passes with every change.
struct SubtaskBed {
    let clock = FixedWallClock(now: day(0, hour: 10))
    let store: InMemoryTrackerStore
    let commands: CommandLayer

    init() async throws {
        store = InMemoryTrackerStore()
        commands = CommandLayer(store: store, clock: clock)
        for key in ["ORG", "WORK"] { try await run(CreateProject(name: key.capitalized, key: key)) }
    }

    @discardableResult
    func run<C: Command>(_ command: C, as actor: Actor = .user) async throws -> C.Output {
        clock.advance(by: 1)
        return try await commands.execute(command, as: actor)
    }

    /// Creates a Task with its subtasks in one step.
    func create(_ tasks: NewTask...) async throws { try await run(CreateTasks(tasks)) }

    func update(_ updates: TaskUpdate...) async throws { try await run(UpdateTasks(updates)) }

    func close(_ task: String, as category: StatusCategory = .completed) async throws {
        try await run(MoveTask(task: task, category: category))
    }

    func undo() async throws { try await run(UndoChange(entryID: try await commands.lastEntry().id)) }

    func details(_ task: String) async throws -> TaskDetails {
        try await commands.execute(GetTask(task: task), as: .user)
    }

    func parent(_ task: String) async throws -> String? { try await details(task).parent?.key.description }

    func subtasks(_ task: String) async throws -> [String] {
        try await details(task).subtasks.map(\.key.description)
    }

    /// The Status categories of these Tasks.
    func categories(_ tasks: String...) async throws -> [StatusCategory] {
        var result: [StatusCategory] = []
        for task in tasks { result.append(try await details(task).status.category) }
        return result
    }

    /// What Trash lists, e.g. "ORG-1 +2" for a Task with two more in it.
    func trash() async throws -> [String] {
        try await commands.execute(ListTrash(), as: .user).map { entry in
            (entry.key ?? entry.title) + (entry.taskCount == 0 ? "" : " +\(entry.taskCount)")
        }.sorted()
    }

    func openKeys() async throws -> [String] {
        try await commands.execute(ListTasks(), as: .user).groups.flatMap(\.tasks).map(\.key.description).sorted()
    }

    /// The message of the error that `body` throws.
    func message(_ body: () async throws -> Void) async -> String? {
        do {
            try await body()
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}

extension NewTask {
    /// A Task of a Project with subtasks.
    static func tree(_ title: String, in project: String? = nil, _ subtasks: NewTask...) -> NewTask {
        NewTask(title: title, fields: TaskFields(projectKey: project), subtasks: subtasks)
    }
}
