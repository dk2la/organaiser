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
        if state.relations[relation.id] == nil { state.relations[relation.id] = relation }
    }

    mutating func remove(_ relation: Relation) throws(CommandError) {
        guard state.relations.removeValue(forKey: relation.id) != nil else {
            throw .notFound("The Relation “\(state.text(of: relation))”")
        }
    }
}
