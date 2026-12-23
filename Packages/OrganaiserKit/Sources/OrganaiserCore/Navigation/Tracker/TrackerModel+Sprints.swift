/// The sprints below their Projects in the sidebar, and the view of one.
extension TrackerModel {
    /// Those to show below the Project; none while it does not use sprints.
    public func sprints(of project: Project.ID) -> [Sprint] { sprints.filter { $0.projectID == project } }

    /// Whether anything about sprints shows for the Project.
    public func usesSprints(_ project: Project.ID) -> Bool { sprints.contains { $0.projectID == project } }

    /// The sprint whose view is open; nil for another view, and for a sprint that is over.
    public var openSprint: Sprint? {
        guard case .sprint(let number, let project) = view else { return nil }
        return sprints(of: project).first { $0.number == number }
    }

    /// Whether the open view is one of a sprint that is over. Nothing new gets into it.
    var isShowingPastSprint: Bool {
        if case .sprint = view { openSprint == nil } else { false }
    }

    /// The state of the sprint whose view is open; nil for another view.
    public var sprintPhase: SprintPhase? { isShowingPastSprint ? .past : openSprint?.phase }

    /// Goes on from the view of a sprint to its Project when that no longer uses sprints, or to Today when it is gone.
    /// What is open over it stays, such as the settings where the user switched them off. Returns whether it did.
    func leaveProjectWithoutSprints() -> Bool {
        guard case .sprint(_, let project) = view, !usesSprints(project) else { return false }
        show(projects.contains { $0.id == project } ? .project(project) : .today)
        return true
    }
}
