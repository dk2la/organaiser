import Foundation
import OrganaiserCore

/// Three Tasks without a Project, T-1 to T-3, named by their Task keys.
struct RelationBed {
    let clock = FixedWallClock(now: day(0, hour: 10))
    let store: InMemoryTrackerStore
    let commands: CommandLayer

    init() async throws {
        store = InMemoryTrackerStore()
        commands = CommandLayer(store: store, clock: clock)
        for title in ["One", "Two", "Three"] { _ = try await create(title) }
    }

    @discardableResult
    func create(_ title: String, in projectKey: String? = nil) async throws -> Task {
        clock.advance(by: 1)
        return try await commands.execute(CreateTask(title: title, projectKey: projectKey), as: .user)
    }

    @discardableResult
    func add(_ task: String, _ kind: TaskRelation.Kind, _ others: String...) async throws -> [TaskRelation] {
        clock.advance(by: 1)
        return try await commands.execute(AddRelation(task: task, kind: kind, others: others), as: .user)
    }

    @discardableResult
    func remove(_ task: String, _ kind: TaskRelation.Kind, _ others: String...) async throws -> [TaskRelation] {
        clock.advance(by: 1)
        return try await commands.execute(RemoveRelation(task: task, kind: kind, others: others), as: .user)
    }

    func move(_ task: String, to category: StatusCategory) async throws {
        clock.advance(by: 1)
        _ = try await commands.execute(MoveTask(task: task, category: category), as: .user)
    }

    /// Undoes the last change, or an earlier one.
    func undo(_ index: Int = 0) async throws {
        let entry = try await commands.execute(ListActivityLog(), as: .user)[index]
        try await commands.execute(UndoChange(entryID: entry.id), as: .user)
    }

    func details(_ task: String) async throws -> TaskDetails {
        try await commands.execute(GetTask(task: task), as: .user)
    }

    /// The Relations of a Task, e.g. "blockedBy T-2".
    func relations(_ task: String) async throws -> [String] { try await details(task).outline }

    func isBlocked(_ task: String) async throws -> Bool { try await details(task).isBlocked }

    func summary() async throws -> String { try await commands.lastEntry().summary }
}

extension TaskDetails {
    var outline: [String] { relations.map { "\($0.kind.rawValue) \($0.key)" } }
}
