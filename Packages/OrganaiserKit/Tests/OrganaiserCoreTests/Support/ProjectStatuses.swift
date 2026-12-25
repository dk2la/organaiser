import OrganaiserCore
import Testing

/// Reading the Statuses of one Project and the Tasks in them (no Project key: the Tasks without a Project).
extension CommandLayer {
    func statuses(_ projectKey: String? = nil) async throws -> [Status] {
        try await execute(ListStatuses(projectKey: projectKey), as: .user)
    }

    func statusNames(_ projectKey: String? = nil) async throws -> [String] {
        try await statuses(projectKey).map(\.name)
    }

    func status(_ name: String, in projectKey: String? = nil) async throws -> Status {
        try #require(try await statuses(projectKey).first { $0.name == name })
    }

    /// The name of the Status `task` is in, checked to be one of its own set.
    func statusName(of task: String) async throws -> String {
        let details = try await execute(GetTask(task: task), as: .user)
        #expect(details.status.id == details.task.statusID)
        #expect(details.status.projectID == details.task.projectID)
        return details.status.name
    }

    /// The titles in each column of the board that has Tasks.
    func board(_ projectKey: String) async throws -> [String: [String]] {
        let columns = try await execute(ListTasks(.board(.project(projectKey))), as: .user).groups
        return Dictionary(uniqueKeysWithValues: columns.filter { !$0.tasks.isEmpty }.map {
            ($0.name, $0.tasks.map(\.title))
        })
    }

    func lastEntry() async throws -> ActivityEntry {
        try #require(try await execute(ListActivityLog(), as: .user).first)
    }
}
