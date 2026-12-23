extension TrackerModel {
    /// Whether the sidebar shows epics below the Project.
    public func hasEpics(_ project: Project.ID) -> Bool { epics.contains { $0.projectID == project } }

    /// The Project whose epics, or one of them, are open: as a page on `path`, also below the page of a Task, or as a
    /// view.
    public func projectOfShownEpics(on path: [AppRoute]) -> Project.ID? {
        for route in path.reversed() {
            switch route {
            case .epics(let project): return project
            case .epic(let id): return project(ofEpic: id)
            case .projects, .projectSettings: return nil
            case .task, .note: continue
            }
        }
        guard case .epic(let id) = view else { return nil }
        return project(ofEpic: id)
    }

    /// What a new Task gets to be in the epic.
    func newTaskFields(inEpic epic: Epic.ID) -> TaskFields {
        let projectID = project(ofEpic: epic)
        return TaskFields(projectKey: projects.first { $0.id == projectID }?.key, epic: epic.uuidString)
    }

    private func project(ofEpic epic: Epic.ID) -> Project.ID? { epics.first { $0.id == epic }?.projectID }
}
