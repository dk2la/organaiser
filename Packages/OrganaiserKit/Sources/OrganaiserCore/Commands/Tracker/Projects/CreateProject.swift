import Foundation

/// Creates a Project with a name, a unique Project key and the default Statuses.
public struct CreateProject: Command, Hashable {
    public static let name = "create_project"
    public static let summary = """
        Create a Project. Its Project key (2 to 10 letters A–Z, stored uppercase, unique among Projects) \
        becomes the prefix of its Tasks' keys, e.g. ORG-1 (change it later with change_project_key). \
        It starts with its own Statuses Backlog, To Do, In Progress, Done and Canceled.
        """
    public static let argumentDescriptions = [
        "name": "The Project's name.",
        "key": "The Project key: 2 to 10 letters A–Z, e.g. ORG. Must not be used by another Project.",
        "starterTasks": """
            Titles of Tasks to create in the new Project right away, in order (ORG-1, ORG-2, …); omit for none.
            """
    ]

    public var name: String
    /// The Project key: 2 to 10 letters A–Z, stored uppercase (`org` becomes `ORG`).
    public var key: String
    /// Titles of Tasks created in the new Project, in order; nil for none.
    public var starterTasks: [String]?

    public init(name: String, key: String, starterTasks: [String]? = nil) {
        self.name = name
        self.key = key
        self.starterTasks = starterTasks
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Project {
        let name = try Project.validName(name)
        let key = try Project.validKey(key)
        if let existing = context.state.project(withKey: key) { throw .projectKeyInUse(existing.key) }

        let titles = (starterTasks ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard !titles.contains(where: \.isEmpty) else {
            throw .validation(field: "starterTasks", message: "A Task needs a title.")
        }
        let project = Project(id: context.newID(), name: name, key: key, createdAt: context.now)
        context.state.projects[project.id] = project
        for status in Status.defaults(of: project.id) { context.state.statuses[status.id] = status }
        let backlog = try context.state.backlog(of: project.id)
        for title in titles {
            let task = Task(
                id: context.newID(), key: context.state.nextTaskKey(prefix: key), title: title,
                statusID: backlog.id, createdAt: context.now, projectID: project.id)
            context.state.tasks[task.id] = task
        }
        return project
    }
}

extension Project {
    /// The allowed length of a Project key.
    static let keyLength = 2...10

    /// `name` trimmed, or a validation error when it is empty.
    static func validName(_ name: String) throws(CommandError) -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw .validation(field: "name", message: "A Project needs a name.") }
        return name
    }

    /// `key` trimmed and uppercased, or a validation error when it is not 2 to 10 letters A–Z.
    static func validKey(_ key: String) throws(CommandError) -> String {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let lettersOnly = key.unicodeScalars.allSatisfy { ("A"..."Z").contains($0) }
        guard lettersOnly, keyLength.contains(key.count), key != TaskKey.noProjectPrefix else {
            throw .validation(
                field: "key",
                message: "A Project key is \(keyLength.lowerBound) to \(keyLength.upperBound) letters A–Z, e.g. ORG."
            )
        }
        return key
    }
}
