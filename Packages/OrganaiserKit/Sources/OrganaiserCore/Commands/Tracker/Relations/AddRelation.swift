/// Adds Relations between a Task and one or more others. One that exists already stays as it is.
public struct AddRelation: Command {
    public static let name = "add_relation"
    public static let summary = """
        Record that a Task is blocked by, blocks, is related to or is a duplicate of other Tasks. Both sides show it: \
        blockedBy on one Task is blocks on the other. A blocked Task is marked until its last blocker is closed. \
        A duplicate moves to the reserved canceled Status Duplicate. It has one original: another one replaces it. \
        Returns all Relations of the Task.
        """
    public static let argumentDescriptions = [
        "task": "The Task key (e.g. T-3) or the Task id.",
        "kind": """
            What the others are to the Task: it is blockedBy them, blocks them, is related to them, is a duplicateOf \
            one of them, or is duplicatedBy them.
            """,
        "others": "The Task keys or ids of the other Tasks; at least one."
    ]

    public var task: String
    public var kind: TaskRelation.Kind
    public var others: [String]

    public init(task: String, kind: TaskRelation.Kind, others: [String]) {
        self.task = task
        self.kind = kind
        self.others = others
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> [TaskRelation] {
        let task = try context.state.task(referencedBy: task)
        guard kind != .duplicateOf || others.count < 2 else {
            throw .validation(field: "others", message: "A Task is a duplicate of one other Task: give only one.")
        }
        var wereOpen = Set([task.id].filter(context.state.isOpen))
        try context.forEachTask(in: others) { context, other throws(CommandError) in
            if context.state.isOpen(other.id) { wereOpen.insert(other.id) }
            try context.add(kind.relation(of: task.id, with: other.id))
        }
        // One that is a duplicate now is closed, and its parent and subtasks may close with it.
        context.closeRelatives(of: wereOpen, keeping: [])
        return context.state.relations(of: task.id)
    }
}

/// Removes Relations between a Task and one or more others.
public struct RemoveRelation: Command {
    public static let name = "remove_relation"
    public static let summary = """
        Remove Relations of a Task, from either side: blocks T-2 on T-1 is the same as blockedBy T-1 on T-2. \
        A Task that is no duplicate any more returns to the Status it had before; moving it to another Status removes \
        that Relation too. Returns the Relations the Task still has.
        """
    public static let argumentDescriptions = [
        "task": "The Task key (e.g. T-3) or the Task id.",
        "kind": "What the others are to the Task, as get_task returns it.",
        "others": "The Task keys or ids of the other Tasks; at least one."
    ]

    public var task: String
    public var kind: TaskRelation.Kind
    public var others: [String]

    public init(task: String, kind: TaskRelation.Kind, others: [String]) {
        self.task = task
        self.kind = kind
        self.others = others
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> [TaskRelation] {
        let task = try context.state.task(referencedBy: task)
        try context.forEachTask(in: others) { context, other throws(CommandError) in
            try context.remove(kind.relation(of: task.id, with: other.id))
        }
        return context.state.relations(of: task.id)
    }
}
