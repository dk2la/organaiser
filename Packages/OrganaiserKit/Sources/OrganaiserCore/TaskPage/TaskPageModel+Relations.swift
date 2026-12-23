/// How the Task is linked to others: what blocks it, what it blocks, its duplicates and what it is related to.
extension TaskPageModel {
    /// The Relations of one kind.
    public struct RelationGroup: Hashable, Sendable, Identifiable {
        public var kind: TaskRelation.Kind
        public var relations: [TaskRelation]

        public var id: TaskRelation.Kind { kind }
    }

    /// The Relations by kind, in the order of the kinds.
    public var relations: [RelationGroup] {
        let relations = Dictionary(grouping: details?.relations ?? [], by: \.kind)
        return TaskRelation.Kind.allCases.compactMap { kind in
            relations[kind].map { RelationGroup(kind: kind, relations: $0) }
        }
    }

    /// Whether an open Task blocks this one.
    public var isBlocked: Bool { details?.isBlocked ?? false }

    /// Links the Task to others, e.g. as blocked by them. Links that exist already stay.
    public func relate(_ kind: TaskRelation.Kind, to others: [Task.ID]) async {
        await run(AddRelation(task: reference, kind: kind, others: others.map(\.uuidString)))
    }

    /// Removes the Relation from both Tasks. A Task that is no duplicate any more returns to its earlier Status.
    public func removeRelation(_ relation: TaskRelation) async {
        await run(RemoveRelation(task: reference, kind: relation.kind, others: [relation.taskID.uuidString]))
    }
}
