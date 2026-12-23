/// What a Relation makes of a Task, to filter by. The raw values are stored in Saved views: never change them.
enum RelationRole: String, CaseIterable {
    /// An open Task blocks it, and it is open itself.
    case blocked
    /// It is open and blocks an open Task.
    case blocking
    case related
    case duplicate
    /// Others are duplicates of it.
    case duplicated

    var name: String {
        switch self {
        case .blocked: "Blocked"
        case .blocking: "Blocking"
        case .related: "Related"
        case .duplicate: "Duplicate"
        case .duplicated: "Has duplicates"
        }
    }
}

/// The roles of all Tasks with Relations, worked out once per query: looking through the Relations for each Task
/// would be slow.
struct RelationRoles {
    private var roles: [Task.ID: Set<RelationRole>] = [:]

    init(_ state: TrackerState) {
        for relation in state.relations.values {
            let (task, other) = (relation.taskID, relation.otherTaskID)
            guard state.tasks[task]?.isInTrash == false, state.tasks[other]?.isInTrash == false else { continue }
            switch relation.kind {
            case .blocks:
                guard state.isOpen(task), state.isOpen(other) else { continue }
                add(.blocking, to: task)
                add(.blocked, to: other)
            case .related:
                add(.related, to: task)
                add(.related, to: other)
            case .duplicate:
                add(.duplicate, to: task)
                add(.duplicated, to: other)
            }
        }
    }

    func of(_ task: Task.ID) -> Set<RelationRole> { roles[task] ?? [] }

    private mutating func add(_ role: RelationRole, to task: Task.ID) {
        roles[task, default: []].insert(role)
    }
}

extension TaskPropertyDefinition {
    static var relation: TaskPropertyDefinition {
        TaskPropertyDefinition(name: "Relation", nameOfNone: "No Relation", isGroupable: false, values: .options(
            isList: true,
            own: { task, context in context.relationRoles.of(task.id).map(\.rawValue) },
            all: { _ in RelationRole.allCases.map { PropertyOption(value: $0.rawValue, name: $0.name) } }))
    }
}
