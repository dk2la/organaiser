extension TaskFields {
    /// Makes these the fields of a new subtask of `parent`: it takes the Project and the priority that are not given,
    /// and in the parent's Project also its epic, unless an epic or a milestone (which brings its epic) is given.
    mutating func inherit(from parent: Task, in state: TrackerState) {
        self.parent = parent.id.uuidString
        projectKey = projectKey ?? parent.projectID.flatMap { state.projects[$0]?.key }
        priority = priority ?? parent.priority
        if epic == nil, milestone == nil, let shared = state.epic(of: parent),
           projectKey.flatMap(state.project(withKey:))?.id == shared.projectID {
            epic = shared.id.uuidString
        }
    }

    /// The parent `task` gets: none when it is cleared, else the given one, else the one it has.
    func parentID(
        for task: Task, clearing: Set<ClearableTaskField>, in state: TrackerState
    ) throws(CommandError) -> Task.ID? {
        guard let reference = try clearing.value(of: .parent, given: parent, current: nil) else {
            return clearing.contains(.parent) ? nil : task.parentID
        }
        let parent = try state.task(referencedBy: reference)
        guard parent.id != task.id else {
            throw .validation(field: "parent", message: "A Task cannot be its own subtask.")
        }
        guard !state.isSubtask(parent.id, of: task.id) else {
            throw .validation(field: "parent", message: """
                \(parent.key) is itself a subtask of \(task.key), directly or through others, so it cannot be its \
                parent.
                """)
        }
        return parent.id
    }
}
