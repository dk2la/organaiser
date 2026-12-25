import Foundation
import OrganaiserCore

/// A Tracker to look at through views. The clock starts at 10:00 on Monday 14 December 2026 in Moscow.
struct ViewTestbed {
    let clock: FixedWallClock
    let commands: CommandLayer

    /// `records` are in the store from the start.
    init(now: Date = day(0, hour: 10), firstWeekday: Int = 2, records: [TrackerRecord] = []) {
        clock = FixedWallClock(now: now, firstWeekday: firstWeekday)
        commands = CommandLayer(store: InMemoryTrackerStore(records: records), clock: clock)
    }

    /// Creates a Task and sets the given properties; a second passes, so Tasks have an order in time.
    @discardableResult
    func task(
        _ title: String,
        in projectKey: String? = nil,
        priority: Priority? = nil,
        deadline: Day? = nil,
        planned: Day? = nil,
        category: StatusCategory? = nil,
        description: String? = nil
    ) async throws -> String {
        clock.advance(by: 1)
        let task = try await commands.execute(CreateTask(title: title, projectKey: projectKey), as: .user)
        let key = task.id.uuidString
        if let priority { try await commands.execute(SetTaskPriority(task: key, priority: priority), as: .user) }
        if let deadline { try await commands.execute(SetTaskDeadline(task: key, deadline: deadline), as: .user) }
        if let planned {
            _ = try await commands.execute(SetTaskPlannedDate(task: key, plannedDate: planned), as: .user)
        }
        if let description {
            _ = try await commands.execute(EditTask(task: key, title: title, description: description), as: .user)
        }
        if let category { _ = try await commands.execute(MoveTask(task: key, category: category), as: .user) }
        return key
    }

    func project(_ name: String, _ key: String) async throws -> Project {
        try await commands.execute(CreateProject(name: name, key: key), as: .user)
    }

    func view(_ query: ViewQuery = ViewQuery()) async throws -> ViewResult {
        try await commands.execute(ListTasks(query), as: .user)
    }

    /// The titles of the Tasks that pass `filter`, in order.
    func titles(_ filter: TaskFilter, closed: ClosedTasks = .all) async throws -> [String] {
        try await view(ViewQuery(filter: filter, closed: closed)).groups.flatMap(\.tasks).map(\.title)
    }

    func titles(where conditions: TaskCondition...) async throws -> [String] {
        try await titles(TaskFilter(conditions: conditions))
    }
}

extension Day {
    /// A day of December 2026; today is Monday the 14th.
    static func december(_ day: Int) -> Day { Day(year: 2026, month: 12, day: day) }
}

extension ViewResult {
    /// The name of each group with the titles of its Tasks.
    var outline: [String] {
        groups.map { "\($0.name): " + $0.tasks.map(\.title).joined(separator: ", ") }
    }
}
