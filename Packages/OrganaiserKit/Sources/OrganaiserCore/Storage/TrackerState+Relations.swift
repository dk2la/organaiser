/// Relations between Tasks. One with a Task that is in Trash or not here (yet) is kept, but is in no list and does
/// not block.
extension TrackerState {
    /// The Relations of `task` as it sees them, by kind and then by Task key.
    func relations(of task: Task.ID) -> [TaskRelation] {
        let found = relations.values.compactMap { relation -> TaskRelation? in
            guard let end = relation.end(for: task), let other = tasks[end.other], !other.isInTrash,
                  let status = status(of: other) else { return nil }
            return TaskRelation(
                id: relation.id, kind: end.kind, taskID: other.id, key: other.key, title: other.title, status: status)
        }
        let place = { (kind: TaskRelation.Kind) in TaskRelation.Kind.allCases.firstIndex(of: kind) ?? 0 }
        return found.sorted {
            (place($0.kind), $0.key.prefix, $0.key.number) < (place($1.kind), $1.key.prefix, $1.key.number)
        }
    }

    /// Whether an open Task blocks `task`, which is open itself.
    func isBlocked(_ task: Task) -> Bool {
        isOpen(task.id) && relations.values.contains { relation in
            relation.kind == .blocks && relation.otherTaskID == task.id && isOpen(relation.taskID)
        }
    }

    /// Whether the Task is here, not in Trash and not closed.
    func isOpen(_ id: Task.ID) -> Bool {
        guard let task = tasks[id], !task.isInTrash, let status = status(of: task) else { return false }
        return !status.category.isClosed
    }

    /// The Relations with a Task that is not here: it has not synced yet, or was deleted on another device.
    var orphanedRelations: Set<Relation.ID> {
        Set(relations.values.filter { tasks[$0.taskID] == nil || tasks[$0.otherTaskID] == nil }.map(\.id))
    }

    /// The Relation in words, with the Task keys of now.
    func text(of relation: Relation) -> String { relation.text { tasks[$0]?.key } }
}
