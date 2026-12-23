/// How the user links Tasks to another one: as its subtasks, or by a Relation.
public enum TaskConnection: String, Hashable, Sendable, CaseIterable, Identifiable {
    /// The other Task becomes the parent.
    case parent
    case blockedBy
    case blocks
    case related
    case duplicateOf

    public var id: Self { self }

    /// What the other Task becomes, e.g. "Blocked by".
    public var name: String {
        switch self {
        case .parent: "Parent Task"
        case .blockedBy: "Blocked by"
        case .blocks: "Blocks"
        case .related: "Related to"
        case .duplicateOf: "Duplicate of"
        }
    }

    /// The action that opens its menu, with its title and shortcut.
    public var action: AppAction {
        switch self {
        case .parent: .setParent
        case .blockedBy: .setBlockedBy
        case .blocks: .setBlocks
        case .related: .setRelated
        case .duplicateOf: .setDuplicateOf
        }
    }

    /// nil for the parent, which is no Relation.
    public var relation: TaskRelation.Kind? {
        switch self {
        case .parent: nil
        case .blockedBy: .blockedBy
        case .blocks: .blocks
        case .related: .related
        case .duplicateOf: .duplicateOf
        }
    }

    /// The change that links `tasks` to `other` as one; nil when there is nothing to do. Without `other` the Tasks
    /// leave their parent.
    func command(for tasks: [Task.ID], with other: Task.ID?) -> (any Command)? {
        let tasks = tasks.filter { $0 != other }.map(\.uuidString)
        guard !tasks.isEmpty else { return nil }
        guard let other = other?.uuidString else {
            return self == .parent ? UpdateTasks(tasks.map { TaskUpdate(task: $0, clear: [.parent]) }) : nil
        }
        guard let relation else {
            return UpdateTasks(tasks.map { TaskUpdate(task: $0, fields: TaskFields(parent: other)) })
        }
        // Told from the other side, one command does it for all of them.
        return AddRelation(task: other, kind: relation.inverse, others: tasks)
    }
}

extension TaskRelation.Kind {
    /// What a Task is to the other one when that is this to it.
    var inverse: TaskRelation.Kind {
        switch self {
        case .blockedBy: .blocks
        case .blocks: .blockedBy
        case .duplicateOf: .duplicatedBy
        case .duplicatedBy: .duplicateOf
        case .related: .related
        }
    }
}

extension PropertyMenuModel {
    /// The Tasks to link `tasks` to, found by what is typed.
    /// - Parameters:
    ///   - excluded: those they are linked to already.
    ///   - hasParent: whether one of them has a parent to take away.
    static func tasks(
        _ connection: TaskConnection, of tasks: [Task.ID], excluding excluded: Set<Task.ID> = [],
        hasParent: Bool = false, commands: CommandLayer
    ) -> PropertyMenuModel {
        let removal = Entry(choice: .task(nil), name: "Remove from Parent")
        let menu = PropertyMenuModel(
            title: connection.name, prompt: connection.action.title,
            entries: connection == .parent && hasParent ? [removal] : [],
            lookup: { text in
                let query = FindTasksToLink(text: text, tasks: tasks, excluded: excluded)
                let found = (try? await commands.execute(query, as: .user)) ?? []
                return found.map { Entry(choice: .task($0), name: $0.title, detail: $0.key.description) }
            })
        menu.findsTasks = true
        return menu
    }

    /// The kinds of Relations, for whoever does not know their keys.
    static func relations() -> PropertyMenuModel {
        PropertyMenuModel(
            title: "Relation", prompt: "Add Relation…",
            entries: TaskConnection.allCases.filter { $0.relation != nil }.map {
                Entry(choice: .connection($0), name: $0.name, detail: $0.action.readableKeys.first)
            })
    }
}
