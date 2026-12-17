import Foundation

/// Gives a Project a new Project key and re-keys its Tasks with it (`ORG-3` becomes `OGR-3`).
/// Every old Task key stays valid as an alias. Task key numbers are never reused: when the new
/// key was used before, its Tasks get fresh numbers from that key's counter.
public struct ChangeProjectKey: Command {
    public static let name = "change_project_key"
    public static let summary = """
        Change a Project's Project key (2 to 10 letters A–Z, unique among Projects). Its Tasks get new keys \
        with the new prefix (ORG-3 becomes OGR-3; if the new key was used before, they get fresh numbers). \
        The old Task keys stay valid as aliases.
        """
    public static let argumentDescriptions = [
        "projectKey": "The current Project key of the Project (any case), e.g. ORG.",
        "newKey": "The new Project key: 2 to 10 letters A–Z, e.g. OGR. Must not be used by another Project."
    ]

    /// The current Project key of the Project (any case).
    public var projectKey: String
    /// The new Project key: 2 to 10 letters A–Z, stored uppercase.
    public var newKey: String

    public init(projectKey: String, newKey: String) {
        self.projectKey = projectKey
        self.newKey = newKey
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Project {
        var project = try context.state.requireProject(withKey: projectKey)
        let newKey = try Project.validKey(newKey)
        guard newKey != project.key else { return project }
        if let existing = context.state.project(withKey: newKey) { throw .projectKeyInUse(existing.key) }

        let tasks = context.state.tasks.values
            .filter { $0.projectID == project.id }
            .sorted { $0.key.number < $1.key.number }
        // A key never used before can take over the old numbers; otherwise its counter hands out new ones.
        let keepsNumbers = (context.state.taskKeyCounters[newKey]?.lastNumber ?? 0) == 0
        for var task in tasks {
            let key = keepsNumbers
                ? TaskKey(prefix: newKey, number: task.key.number)
                : context.state.nextTaskKey(prefix: newKey)
            task.rekey(to: key)
            context.state.tasks[task.id] = task
        }
        if keepsNumbers, let old = context.state.taskKeyCounters[project.key], old.lastNumber > 0 {
            context.state.taskKeyCounters[newKey] = TaskKeyCounter(prefix: newKey, lastNumber: old.lastNumber)
        }

        project.key = newKey
        context.state.projects[project.id] = project
        return project
    }
}
