import Foundation

extension TaskFields {
    /// Makes these the fields of a new subtask of `parent`: it takes the Project and the priority that are not given,
    /// and in the parent's Project also its epic, unless an epic or a milestone (which brings its epic) is given.
    /// What is `cleared` it does not take.
    mutating func inherit(from parent: Task, clearing cleared: Set<ClearableTaskField>, in state: TrackerState) {
        self.parent = parent.id.uuidString
        if !cleared.contains(.projectKey) {
            projectKey = projectKey ?? parent.projectID.flatMap { state.projects[$0]?.key }
        }
        if !cleared.contains(.priority) { priority = priority ?? parent.priority }
        if !cleared.contains(.epic), epic == nil, milestone == nil, let shared = state.epic(of: parent),
           projectKey.flatMap(state.project(withKey:))?.id == shared.projectID {
            epic = shared.id.uuidString
        }
    }

    /// The parent `task` gets: none when it is cleared, else the given one, else the one it has. Whether that closes a
    /// loop is for `checkParent(of:)`.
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
        return parent.id
    }
}

extension TrackerState {
    /// Refuses the parent that a command gave `task` when that closed a loop. Call it after all changes of the
    /// command, so that their order does not matter.
    func checkParent(of task: Task.ID) throws(CommandError) {
        guard let task = tasks[task], let parent = task.parentID.flatMap({ tasks[$0] }),
              isSubtask(parent.id, of: task.id) else { return }
        throw .validation(field: "parent", message: """
            \(parent.key) is itself a subtask of \(task.key), directly or through others, so it cannot be its \
            parent.
            """)
    }
}
