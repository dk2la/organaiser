extension CommandContext {
    /// Runs `body` for the Task each of `references` means; an error names the one it is about.
    mutating func forEachTask(
        in references: [String], _ body: (inout CommandContext, Task) throws(CommandError) -> Void
    ) throws(CommandError) {
        guard !references.isEmpty else {
            throw .validation(field: "others", message: "Give at least one other Task.")
        }
        for (index, reference) in references.enumerated() {
            do throws(CommandError) {
                try body(&self, try state.task(referencedBy: reference))
            } catch {
                throw .item(path: "others[\(index)]", name: reference, error: error)
            }
        }
    }

    mutating func add(_ relation: Relation) throws(CommandError) {
        guard relation.taskID != relation.otherTaskID else {
            throw .validation(field: "others", message: "A Task cannot have a Relation to itself.")
        }
        if relation.kind == .blocks, state.relations[relation.reversed.id] != nil {
            throw .validation(field: "others", message: """
                \(state.text(of: relation.reversed).replacing(" blocks ", with: " already blocks ")), \
                and two Tasks cannot block each other. Remove that Relation first.
                """)
        }
        if relation.kind == .duplicate { return try markDuplicate(relation) }
        if state.relations[relation.id] == nil { state.relations[relation.id] = relation }
    }

    mutating func remove(_ relation: Relation) throws(CommandError) {
        guard let removed = state.relations.removeValue(forKey: relation.id) else {
            throw .notFound("The Relation “\(state.text(of: relation))”")
        }
        guard relation.kind == .duplicate, state.originals(of: relation.taskID).isEmpty,
              var task = state.tasks[relation.taskID], state.isInDuplicate(task) else { return }
        let doneAt = state.completionBeforeDuplicate(of: task)
        task.enter(try state.status(of: task, before: removed), at: now)
        if task.doneAt != nil, let doneAt {
            // It is not completed now, so it does not join the sprint of now either.
            task.doneAt = doneAt
            settledSprints.insert(task.id)
        }
        state.tasks[task.id] = task
        state.placeAtTopOfGroup([task.id], now: now)
    }

    /// Moves the Task to Duplicate. It has one original, so a Relation to another one goes.
    private mutating func markDuplicate(_ relation: Relation) throws(CommandError) {
        guard var task = state.tasks[relation.taskID], let original = state.tasks[relation.otherTaskID] else {
            throw .notFound("The Task")
        }
        guard !state.isDuplicate(original.id, of: task.id) else {
            throw .validation(field: "others", message: """
                \(original.key) is itself a duplicate of \(task.key), directly or through others. Remove that Relation \
                first.
                """)
        }
        let earlier = state.originals(of: task.id)
        let isInDuplicate = state.isInDuplicate(task)
        let previous = isInDuplicate ? earlier.compactMap(\.previousStatusID).first : task.statusID
        for other in earlier { state.relations[other.id] = nil }
        state.relations[relation.id] = Relation(
            .duplicate, from: relation.taskID, to: relation.otherTaskID, previousStatusID: previous)
        guard !isInDuplicate else { return }
        task.enter(state.requireDuplicate(of: task.projectID), at: now)
        state.tasks[task.id] = task
    }
}
