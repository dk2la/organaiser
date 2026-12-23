import Foundation

/// Creating and changing Tasks from the open view.
extension TrackerModel {
    // MARK: Creating a Task

    /// Whether the group can take a new Task. Groups of closed Tasks do not: nobody writes down a finished Task.
    public func canCreateTask(in group: TaskGroup) -> Bool {
        result.flatMap { group.newTaskFields(projects: projects, today: $0.today) } != nil
            && result?.category(of: group)?.isClosed != true
    }

    /// What a new Task gets from the open view, and from the group whose `+` was used: the values the dialog for it
    /// starts with (`NewTaskModel`).
    public func newTaskFields(in group: TaskGroup? = nil) -> TaskFields {
        let today = result?.today
        var fields = TaskFields()
        if let group, let today { fields = group.newTaskFields(projects: projects, today: today) ?? fields }
        switch view {
        case .project(let id):
            fields.projectKey = projects.first { $0.id == id }?.key
        case .today where group == nil:
            fields.plannedDate = today
        case .saved:
            // What the group gives counts more than the filter.
            let wanted = options.settings.query.filter?.newTaskFields(projects: projects) ?? TaskFields()
            fields.projectKey = fields.projectKey ?? wanted.projectKey
            fields.priority = fields.priority ?? wanted.priority
            fields.agent = fields.agent ?? wanted.agent
            fields.addLabels = fields.addLabels.map { $0 + (wanted.addLabels ?? []) } ?? wanted.addLabels
        case .today, .allTasks, .withoutProject:
            break
        }
        return fields
    }

    /// Opens the field for a new Task: in `group`, which gives the Task its value, or for the whole view. A board
    /// then uses the column where the Task lands.
    public func startNewTask(in group: TaskGroup? = nil) {
        let group = group ?? (place.layout == .board ? groups.first { $0.id == result?.newTaskGroupID } : nil)
        var prompt = group.map { "New Task in \($0.name)" } ?? "New Task"
        if group == nil {
            if view == .today { prompt = "New Task for today" }
            if case .project(let id) = view, let project = projects.first(where: { $0.id == id }) {
                prompt = "New Task in \(project.name)"
            }
        }
        newTask = NewTaskDraft(prompt: prompt, group: group?.id, fields: newTaskFields(in: group))
    }

    /// The group that holds the open field; nil when it stands above the groups.
    public var newTaskGroup: TaskGroup.ID? {
        newTask?.group.flatMap { id in groups.contains { $0.id == id } ? id : nil }
    }

    /// Creates the Task that is written and empties the field for the next one.
    public func createTask() async {
        guard let draft = newTask else { return }
        do {
            _ = try await commands.execute(
                CreateTasks([NewTask(title: draft.title, fields: draft.fields)]), as: .user)
            if newTask == draft { newTask?.title = "" }
        } catch {
            newTask?.errorMessage = error.messageForOneTask
        }
        await refresh()
    }

    public func cancelNewTask() {
        newTask = nil
    }

    // MARK: Changing Tasks

    /// Whether a dropped Task can get the group's value.
    public func acceptsDrop(on group: TaskGroup) -> Bool {
        group.values(projects: projects) != nil
    }

    /// Gives the Tasks the value of the group they were dropped on, as one change. A group of a Status category
    /// stands for the first Status each Task's own set has there.
    public func drop(_ tasks: [Task.ID], on group: TaskGroup) async {
        guard !tasks.isEmpty, let values = group.values(projects: projects) else { return }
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
