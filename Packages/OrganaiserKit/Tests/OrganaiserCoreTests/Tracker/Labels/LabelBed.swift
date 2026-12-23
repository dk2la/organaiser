import OrganaiserCore

/// Making labels and reading those of a Task, as the user sees them.
extension CommandLayer {
    @discardableResult
    func label(_ name: String, _ color: LabelColor? = nil, in projectKey: String? = nil) async throws -> TaskLabel {
        try await execute(CreateLabel(name: name, color: color, projectKey: projectKey), as: .user)
    }

    /// The names of the labels of a Task, in order.
    func labels(of task: String) async throws -> [String] {
        try await execute(GetTask(task: task), as: .user).labels.map(\.name)
    }

    /// The names of all labels, those of a Project with its Project key.
    func labelNames() async throws -> [String] {
        let projects = try await execute(ListProjects(), as: .user)
        return try await execute(ListLabels(), as: .user).map { label in
            (projects.first { $0.id == label.projectID }.map { $0.key + " " } ?? "") + label.name
        }
    }

    @discardableResult
    func update(
        _ task: String, _ fields: TaskFields = TaskFields(), clear: [ClearableTaskField]? = nil
    ) async throws -> Task {
        try await execute(UpdateTasks([TaskUpdate(task: task, fields: fields, clear: clear)]), as: .user)[0]
    }

    func undoLastEntry() async throws {
        try await execute(UndoChange(entryID: try await lastEntry().id), as: .user)
    }

    /// Projects ORG and WORK; the shared labels “Bug” and “Idea”, and “Design” in both Projects.
    static func withLabels(_ commands: CommandLayer = makeCommandLayer()) async throws -> CommandLayer {
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        try await commands.label("Bug", .red)
        try await commands.label("Idea")
        try await commands.label("Design", .blue, in: "ORG")
        try await commands.label("Design", .green, in: "WORK")
        return commands
    }
}
