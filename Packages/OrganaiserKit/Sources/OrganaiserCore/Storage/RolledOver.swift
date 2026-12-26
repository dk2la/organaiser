import Foundation

/// Remembers that every sprint of some data that is over had its result. In later data only the Tasks that changed
/// since can ask for another one, so not all of them have to be looked at after every change.
///
/// It does not hold the Tasks.
struct RolledOver: Sendable {
    let sprints: SprintIndex
    private let statuses: [Status.ID: Status]
    private let projects: [Project.ID: Project]
    private let tasks: TaskTable.Version

    init(_ state: TrackerState, _ sprints: SprintIndex) {
        self.sprints = sprints
        statuses = state.statuses
        projects = state.projects
        tasks = state.tasks.version
    }

    /// The Tasks of `state` whose sprint can have a new result; nil when it can be any of them: also when another
    /// sprint ended, or a Status, a Project or a plan changed.
    func changedTasks(in state: TrackerState, at now: Date) -> [Task]? {
        guard sprints.isSame(for: state, at: now), statuses == state.statuses, projects == state.projects
        else { return nil }
        return state.tasks.ids(changedSince: tasks)?.compactMap { state.tasks[$0] }
    }
}
