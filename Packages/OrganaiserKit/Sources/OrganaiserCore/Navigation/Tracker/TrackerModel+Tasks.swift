import Foundation

/// Creating and changing Tasks from the open view.
extension TrackerModel {
    // MARK: Creating a Task

    /// Whether the group can take a new Task. Groups of closed Tasks and of a sprint that is over do not: nobody writes
    /// down a finished Task.
    public func canCreateTask(in group: TaskGroup) -> Bool { canCreateTask(in: GroupPart(group)) }

    public func canCreateTask(in part: GroupPart) -> Bool {
        guard !isShowingPastSprint, let result,
              part.newTaskFields(projects: projects, today: result.today) != nil else { return false }
        return ![part.group, part.subgroup].compactMap(\.self).contains {
            result.category(of: $0)?.isClosed == true || result.sprint(of: $0)?.phase == .past
        }
    }

    /// The column of a board that shows one at a time, if a new Task can start in it: pass it to
    /// `TaskActionsModel.startNewTask(in:)`.
    public var shownColumnForNewTask: TaskGroup? {
        guard place.layout == .board, let column = groups.first(where: { $0.id == shownColumn }) else { return nil }
        return canCreateTask(in: column) ? column : nil
    }

    public func newTaskFields(in group: TaskGroup? = nil) -> TaskFields {
        newTaskFields(in: group.map { GroupPart($0) })
    }

    /// What a new Task gets from the open view, and from the group or the part of it whose `+` was used: the values
    /// the dialog for it starts with (`NewTaskModel`).
    public func newTaskFields(in part: GroupPart?) -> TaskFields {
        let today = result?.today
        var fields = TaskFields()
        if let part, let today { fields = part.newTaskFields(projects: projects, today: today) ?? fields }
        switch view {
        case .project(let id): fields.projectKey = projects.first { $0.id == id }?.key
        case .sprint(let number, let project):
            fields.projectKey = projects.first { $0.id == project }?.key
            let isGroupedBySprint = [part?.group, part?.subgroup].contains { $0?.property == .sprint }
            if !isGroupedBySprint, !isShowingPastSprint {
                fields.sprint = Sprint.id(number, of: project).uuidString
            }
        case .today where part == nil: fields.plannedDate = today
        case .today, .allTasks, .withoutProject, .saved: break
        }
        // What the view and the group give counts more than the filter.
        var wanted = options.settings.query.filter?.newTaskFields(projects: projects) ?? TaskFields()
        if fields.epic != nil || fields.milestone != nil { (wanted.epic, wanted.milestone) = (nil, nil) }
        fields = fields.merging(wanted)
        fields.projectKey = fields.projectKey ?? owner(of: fields)?.key
        return fields
    }

    /// The Project whose Tasks can have the epic, milestone, sprint and labels of `fields`; nil when any can.
    private func owner(of fields: TaskFields) -> Project? {
        guard let result else { return nil }
        let milestone = result.milestones.first { $0.id.uuidString == fields.milestone }
        let epic = result.epics.first { $0.id.uuidString == fields.epic || $0.id == milestone?.epicID }
        let label = result.labels.first {
            $0.projectID != nil && fields.addLabels?.contains($0.id.uuidString) == true
        }
        let sprint = result.sprints?.first { $0.id.uuidString == fields.sprint }
        guard let id = epic?.projectID ?? sprint?.projectID ?? label?.projectID else { return nil }
        return projects.first { $0.id == id }
    }

    // MARK: Changing Tasks

    /// Whether a dropped Task can get the group's value.
    public func acceptsDrop(on group: TaskGroup) -> Bool {
        acceptsDrop(on: GroupPart(group))
    }

    public func acceptsDrop(on part: GroupPart) -> Bool { part.values(projects: projects) != nil }

    /// Gives the Tasks the value of the group they were dropped on, as one change. A group of a Status category
    /// stands for the first Status each Task's own set has there.
    public func drop(_ tasks: [Task.ID], on group: TaskGroup) async { await drop(tasks, on: GroupPart(group)) }

    /// Dropped where a column and a swimlane meet, the Tasks get the values of both.
    public func drop(_ tasks: [Task.ID], on part: GroupPart) async {
        guard !tasks.isEmpty, let values = part.values(projects: projects) else { return }
        await run(UpdateTasks(tasks.map {
            TaskUpdate(task: $0.uuidString, fields: values.fields, clear: values.clear)
        }))
    }

    public func move(_ task: Task.ID, to status: Status.ID) async {
        await run(MoveTask(task: task.uuidString, statusID: status))
    }

    public func moveToTrash(_ task: Task.ID) async {
        if await run(DeleteTask(task: task.uuidString)) { navigator.close(task: task) }
    }

    /// Runs `command` as the user, keeps its error for the screen and shows the result.
    @discardableResult
    func run(_ command: some Command) async -> Bool {
        await output(of: command) != nil
    }

    /// What `command` returns, run like `run`; nil when it failed.
    func output<C: Command>(of command: C) async -> C.Output? {
        var output: C.Output?
        do {
            output = try await commands.execute(command, as: .user)
            errorMessage = nil
        } catch {
            errorMessage = error.messageForOneTask
        }
        await refresh()
        return output
    }

    // MARK: Going to a Task

    /// Opens the Task that has this Task key or had it earlier, in any case.
    public func openTask(withKey text: String) async {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        do {
            let details = try await commands.execute(GetTask(task: key), as: .user)
            errorMessage = nil
            navigator.open(task: details.task.id)
        } catch {
            errorMessage = "No Task has the key “\(key.uppercased())”."
        }
    }
}

private extension CommandError {
    /// The message without the place of the Task in a bulk command, which the user did not write.
    var messageForOneTask: String {
        guard case .item(_, _, let error) = self else { return localizedDescription }
        return error.localizedDescription
    }
}
