import Foundation

/// A Task that is being written, made to fit the Tracker data, and what the new-Task dialog offers for it. It is not
/// in `CommandCatalog`: an Agent gets the same from `save_draft` and the lists.
///
/// The Task may refer to anything by name or id. A Status and labels of another Project become their counterparts, as
/// when a Task moves, so this is also how the dialog changes the Project. What refers to nothing is left out.
public struct PrepareNewTask: Query {
    public static let name = "prepare_new_task"

    public var task: NewTask

    public init(_ task: NewTask) {
        self.task = task
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> NewTaskForm {
        let state = context.state
        var scratch = context
        var (task, dropped) = scratch.fitting(task)
        let parent = task.fields.parent.flatMap { try? state.task(referencedBy: $0) }
        if let parent { task.fields.inherit(from: parent, clearing: Set(task.clear ?? []), in: state) }
        let project = task.fields.projectKey.flatMap(state.project(withKey:))
        let statuses = state.statuses(of: project?.id)
        let chosen = task.fields.status.flatMap(UUID.init(uuidString:))
        let status = if let status = statuses.first(where: { $0.id == chosen }) {
            status
        } else {
            try state.backlog(of: project?.id)
        }
        // Creating it tells which sprint it gets, whichever way: by name, as "current", or from its parent.
        let created = try? scratch.createTask(NewTask(title: "-", fields: task.fields, clear: task.clear))
        return NewTaskForm(
            task: task, dropped: dropped, project: project, parent: parent.flatMap(state.summary(of:)),
            status: status, milestone: task.fields.milestone.flatMap(state.milestoneSummary),
            sprint: created.flatMap { scratch.sprints().sprint(of: $0) },
            projects: state.orderedProjects, statuses: statuses, labels: state.labels(forTasksIn: project?.id),
            agents: context.derived?.agentNames(in: state) ?? state.agentNames,
            epics: project.map { state.epics(of: $0.id).map(EpicSummary.init) } ?? [],
            sprints: project.map { scratch.sprints().plannable(in: $0.id) } ?? [])
    }
}

/// What `PrepareNewTask` returns. A property that only some Projects use gets its values here, empty for a Project
/// that does not use it.
public struct NewTaskForm: Hashable, Sendable {
    /// The Task with the Status, the labels and the parent as ids and the Project as its key.
    public var task: NewTask
    /// The names of the fields that are left out, in whole or in part, as in `SavedDraft`.
    public var dropped: [String]
    public var project: Project?
    /// The Task it becomes a subtask of.
    public var parent: TaskSummary?
    /// The one the Task gets: the first Backlog Status unless another one is chosen.
    public var status: Status
    /// The one the Task gets, which belongs to its epic.
    public var milestone: MilestoneSummary?
    /// The one the Task gets, also from its parent.
    public var sprint: Sprint?

    // MARK: To choose from

    public var projects: [Project]
    public var statuses: [Status]
    public var labels: [TaskLabel]
    public var agents: [String]
    /// Those of the Project, closed ones too.
    public var epics: [EpicSummary]
    /// The current and the upcoming ones of the Project.
    public var sprints: [Sprint]
}

extension TrackerState {
    fileprivate func milestoneSummary(_ id: String) -> MilestoneSummary? {
        UUID(uuidString: id).flatMap { milestones[$0] }.map(MilestoneSummary.init)
    }
}

extension CommandContext {
    /// `task` with ids, its references to another Project's Statuses and labels swapped for those of its own.
    fileprivate mutating func fitting(_ task: NewTask) -> (task: NewTask, dropped: [String]) {
        var task = task
        var dropped: [String] = []
        if let reference = task.fields.projectKey {
            let project = state.project(withKey: reference)
                ?? state.orderedProjects.first { $0.id.uuidString == reference }
            if project == nil { dropped.append("projectKey") }
            task.fields.projectKey = project?.key
        }
        let (usable, others) = usable(draftContent(moved(task, inheriting: nil)).task, below: nil)
        return (usable, dropped + others)
    }

    /// `inherited` is the Project of the Task this one is a subtask of.
    private func moved(_ task: NewTask, inheriting inherited: Project.ID?) -> NewTask {
        var task = task
        let parent = task.fields.parent.flatMap { try? state.task(referencedBy: $0) }
        let project = task.fields.projectKey.flatMap(state.project(withKey:))
        let home = task.isWithoutProject ? nil : project?.id ?? parent?.projectID ?? inherited
        if let category = task.fields.category, task.fields.status == nil {
            task.fields.status = state.statuses(in: category, of: home).first?.id.uuidString
            task.fields.category = nil
        }
        if let status = task.fields.status.flatMap(UUID.init(uuidString:)).flatMap({ state.statuses[$0] }),
           status.projectID != home {
            task.fields.status = state.statuses(of: home).counterpart(of: status)?.id.uuidString
        }
        task.fields.labels = task.fields.labels?.map { reference in
            state.labelIDs([reference], forTasksIn: home).first?.uuidString ?? reference
        }
        task.subtasks = task.subtasks?.map { moved($0, inheriting: home) }
        return task
    }
}
