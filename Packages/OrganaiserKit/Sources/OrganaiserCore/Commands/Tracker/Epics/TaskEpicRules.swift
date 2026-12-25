import Foundation

/// How Tasks get an epic and a milestone, which always belongs to the epic.
extension TaskFields {
    /// Sets the epic and the milestone of `task`, which is in its new Project already.
    ///
    /// - Another epic, or none, takes the milestone away unless a milestone of the new epic is given.
    /// - A milestone alone brings its epic with it. Its name is looked up in the epic the Task has, or when it has none
    ///   in all epics of the Project; an id can be of any of them.
    func applyEpic(
        to task: inout Task, clearing: Set<ClearableTaskField>, in state: TrackerState
    ) throws(CommandError) {
        let newEpic = try epic.map { reference throws(CommandError) in
            try state.epic(reference, forTasksIn: task.projectID, field: "epic")
        }
        // Only refuses what is both given and cleared; the ids are set below.
        _ = try clearing.value(of: .epic, given: epic, current: nil)
        let newMilestone = try clearing.value(of: .milestone, given: milestone, current: nil)

        if clearing.contains(.epic) {
            guard newMilestone == nil else {
                throw .validation(field: "milestone", message: "Give a milestone or clear the epic, not both.")
            }
            task.epicID = nil
            task.milestoneID = nil
        } else if let newEpic, newEpic.id != task.epicID {
            task.epicID = newEpic.id
            task.milestoneID = nil
        }
        if clearing.contains(.milestone) { task.milestoneID = nil }
        if let newMilestone {
            let found = try state.milestone(newMilestone, for: task, onlyIn: newEpic)
            task.epicID = found.epicID
            task.milestoneID = found.id
        }
    }
}

extension TrackerState {
    /// The epic for a Task of the Project, by name or id, or an error on `field`.
    func epic(_ reference: String, forTasksIn projectID: Project.ID?, field: String) throws(CommandError) -> Epic {
        let projectID = try Self.required(projectID, field: field)
        let own = epics(of: projectID)
        if let named = try epic(named: reference, among: own, field: field) { return named }
        guard let epic = UUID(uuidString: reference.trimmed).flatMap({ epics[$0] }) else {
            throw .validation(field: field, message: """
                There is no epic “\(reference.trimmed)” in Project \(projects[projectID]?.key ?? "")\
                .\(own.map(\.name).listed(as: "epics")) create_epic adds one.
                """)
        }
        return try checked(epic, forTasksIn: projectID, field: field)
    }

    private static func required(_ projectID: Project.ID?, field: String) throws(CommandError) -> Project.ID {
        guard let projectID else {
            throw .validation(
                field: field, message: "Only Tasks of a Project can be in an epic: give a projectKey too.")
        }
        return projectID
    }

    private func checked(
        _ epic: Epic, forTasksIn projectID: Project.ID, field: String
    ) throws(CommandError) -> Epic {
        guard epic.projectID != projectID else { return epic }
        throw .validation(field: field, message: """
            “\(epic.name)” is an epic of Project \(projects[epic.projectID]?.key ?? ""), not of \
            Project \(projects[projectID]?.key ?? "").
            """)
    }

    /// The milestone `reference` means for `task`; `epic` is the one given with it.
    fileprivate func milestone(
        _ reference: String, for task: Task, onlyIn epic: Epic?
    ) throws(CommandError) -> Milestone {
        let projectID = try Self.required(task.projectID, field: "milestone")
        let owners = (epic ?? self.epic(of: task)).map { [$0] } ?? epics(of: projectID)
        if let named = try milestone(named: reference, in: owners, field: "milestone") { return named }
        guard let milestone = UUID(uuidString: reference.trimmed).flatMap({ milestones[$0] }),
              let owner = epics[milestone.epicID]
        else { throw .validation(field: "milestone", message: noMilestone(reference, in: owners)) }
        if let epic, owner.id != epic.id {
            throw .validation(field: "milestone", message: """
                The milestone “\(milestone.name)” is in the epic “\(owner.name)”, not in “\(epic.name)”.
                """)
        }
        _ = try checked(owner, forTasksIn: projectID, field: "milestone")
        return milestone
    }
}
