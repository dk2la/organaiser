/// The property menus over the list and board.
extension TaskActionsModel {
    /// Opens the menu of `property`: on the page the user looks at, otherwise next to the row for the target Tasks.
    func openMenu(for property: EditableProperty, on row: Row?) -> Bool {
        if row == nil {
            if let page = activePage {
                guard page.hasChoices(for: property) || page.setProperties.contains(property) else {
                    notice = Self.nothingToChoose(for: property)
                    return true
                }
                page.openMenu = .property(property)
                return true
            }
            guard navigator.openTask == nil else { return true }  // The page is still loading.
        }
        let tasks = target(on: row)
        guard let row = row ?? menuRow(for: tasks) else { return true }
        menu = nil
        isOpeningMenu = true
        enqueue { [self] in
            defer { isOpeningMenu = false }
            // Looked up now: an earlier change may have given them other values.
            let tasks = tasks.compactMap(task)
            guard !tasks.isEmpty, let content = await content(for: property, of: tasks), isOpeningMenu else { return }
            if tasks.count > 1 { content.prompt = Self.prompt(for: property, count: tasks.count) }
            menu = OpenMenu(purpose: .property(property), tasks: tasks, row: row, content: content)
        }
        return true
    }

    /// Says how many Tasks change: the menu can stand next to one that is not selected.
    private static func prompt(for property: EditableProperty, count: Int) -> String {
        switch property {
        case .status: "Change Status of \(count) Tasks…"
        case .project: "Move \(count) Tasks to Project…"
        case .priority, .labels, .agent, .epic, .plannedDate, .deadline: "Set \(property.name) of \(count) Tasks…"
        }
    }

    /// The highlighted row; without one the first of the Tasks, which then is highlighted.
    func menuRow(for tasks: [Task.ID]) -> Row? {
        if selection.highlight == nil, let first = tasks.first,
           let group = selection.groups.first(where: { $0.tasks.contains(first) }) {
            selection.highlight(first, in: group.id)
        }
        if selection.highlight != nil { revealHighlight(.right) }
        return selection.highlight
    }

    /// Closes the menu without a change.
    public func closeMenu() {
        menu = nil
        isOpeningMenu = false
    }

    /// Gives the Tasks of the open menu what was chosen in it, as one change. Those that have it already stay as
    /// they are.
    public func choose(_ choice: PropertyChoice) {
        guard let menu else { return }
        guard case .property(let property) = menu.purpose else {
            self.menu = nil
            if case .connection(let connection) = menu.purpose { connect(connection, menu.tasks, to: choice) }
            return
        }
        if case .newLabel(let new) = choice { return makeLabel(new, in: menu) }
        if case .label = choice {} else { self.menu = nil }  // The menu of labels stays for more.
        guard let change = choice.change(of: property) else { return }
        let changed = menu.tasks.filter { !has(choice, $0, property) }
        guard !changed.isEmpty else { return }
        enqueue { [self] in
            await run(UpdateTasks(changed.map {
                TaskUpdate(task: $0.id.uuidString, fields: change.fields, clear: change.clear)
            }))
        }
    }

    /// Makes the label and puts it on the Tasks of the menu, which stays open and lists it.
    private func makeLabel(_ new: NewLabel, in menu: OpenMenu) {
        enqueue { [self] in
            do {
                let label = try await tracker.commands.execute(new.command, as: .user)
                menu.content.add(label)
                await run(UpdateTasks(menu.tasks.map {
                    TaskUpdate(task: $0.id.uuidString, fields: TaskFields(addLabels: [label.id.uuidString]))
                }))
            } catch {
                tracker.errorMessage = error.localizedDescription
            }
        }
    }

    private func has(_ choice: PropertyChoice, _ task: Task, _ property: EditableProperty) -> Bool {
        switch choice {
        case .status(let status): task.statusID == status.id
        case .category: false  // The command leaves the ones in the category alone.
        case .priority(let priority): task.priority == priority
        case .project(let project): task.projectID == project?.id
        // The menu stayed open, so the Tasks may have changed since.
        case .label, .newLabel: false
        case .agent(let agent): task.agent == agent
        case .epic(let epic): task.epicID == epic?.id
        case .day(let day): (property == .deadline ? task.deadline : task.plannedDate) == day
        default: true
        }
    }

    private func content(for property: EditableProperty, of tasks: [Task]) async -> PropertyMenuModel? {
        switch property {
        case .status: await statusMenu(of: tasks)
        case .priority: .priority(values: Set(tasks.map(\.priority)))
        case .project: .project(tracker.projects, values: Set(tasks.map(\.projectID)))
        case .labels: await labelMenu(of: tasks)
        case .agent: await agentMenu(of: tasks)
        case .epic: await epicMenu(of: tasks)
        case .plannedDate: .day(property, commands: tracker.commands, values: Set(tasks.map(\.plannedDate)))
        case .deadline: .day(property, commands: tracker.commands, values: Set(tasks.map(\.deadline)))
        }
    }

    /// The Statuses of the Tasks' Project, or the categories when the Tasks are in different ones.
    private func statusMenu(of tasks: [Task]) async -> PropertyMenuModel? {
        let current = Set(tasks.compactMap(status))
        let projects = Set(tasks.map(\.projectID))
        guard projects.count == 1, let projectID = projects.first else {
            let categories = Set(current.map(\.category))
            return .category(current: categories.count == 1 ? categories.first : nil)
        }
        do {
            let key = tracker.projects.first { $0.id == projectID }?.key
            var statuses = try await tracker.commands.execute(ListStatuses(projectKey: key), as: .user)
            guard current.count == 1, let shared = current.first else { return .status(statuses, current: nil) }
            // Duplicate is a Status nobody chooses, but it shows that the Tasks are in it.
            if !statuses.contains(where: { $0.id == shared.id }) { statuses.append(shared) }
            return .status(statuses, current: shared)
        } catch {
            tracker.errorMessage = error.localizedDescription
            return nil
        }
    }

    /// The one Project all the Tasks are in; nil when they are in several, or in none.
    private func sharedProject(of tasks: [Task]) -> Project? {
        let ids = Set(tasks.map(\.projectID))
        return ids.count == 1 ? tracker.projects.first { $0.id == ids.first } : nil
    }

    /// The labels that all the Tasks can have. Those that all of them have are marked.
    private func labelMenu(of tasks: [Task]) async -> PropertyMenuModel? {
        await menu(for: .labels) { () async throws(CommandError) in
            let project = sharedProject(of: tasks)
            let labels = try await tracker.commands.labels(forTasksIn: project)
            let current = labels.filter { label in tasks.allSatisfy { $0.labelIDs?.contains(label.id) ?? false } }
            return .labels(labels, current: current, project: project)
        }
    }

    private func agentMenu(of tasks: [Task]) async -> PropertyMenuModel? {
        await menu(for: .agent) { () async throws(CommandError) in
            .agent(try await tracker.commands.agents(), values: Set(tasks.map(\.agent)))
        }
    }

    private func epicMenu(of tasks: [Task]) async -> PropertyMenuModel? {
        guard let project = sharedProject(of: tasks) else {
            notice = "Only Tasks of the same Project can be in an epic."
            return nil
        }
        return await menu(for: .epic) { () async throws(CommandError) in
            let epics = try await tracker.commands.epics(of: project)
            // A Task that moved here can still name an epic of its old Project, which does not count.
            let values = Set(tasks.map { task in epics.first { $0.id == task.epicID }?.id })
            return epics.contains { !$0.state.isClosed || values.contains($0.id) }
                ? .epic(epics, values: values) : nil
        }
    }

    /// Runs `make`, and says why there is no menu when there is none.
    private func menu(
        for property: EditableProperty, make: () async throws(CommandError) -> PropertyMenuModel?
    ) async -> PropertyMenuModel? {
        do {
            let menu = try await make()
            if menu == nil { notice = Self.nothingToChoose(for: property) }
            return menu
        } catch {
            tracker.errorMessage = error.localizedDescription
            return nil
        }
    }

    private static func nothingToChoose(for property: EditableProperty) -> String {
        switch property {
        case .epic: "The Project has no open epics."
        case .status, .priority, .labels, .agent, .project, .plannedDate, .deadline: "There is nothing to choose from."
        }
    }

    /// The properties to offer for a Task in its right-click menu: the epic only where it is in use.
    public func properties(for task: Task.ID) -> [EditableProperty] {
        let projectID = self.task(task)?.projectID
        return EditableProperty.allCases.filter { property in
            switch property {
            case .epic: tracker.result?.epics.contains { $0.projectID == projectID && !$0.state.isClosed } == true
            case .status, .priority, .labels, .agent, .project, .plannedDate, .deadline: true
            }
        }
    }
}

extension PropertyChoice {
    /// What sets the property to the choice; nil for one that is not a value.
    func change(of property: EditableProperty) -> GroupValues? {
        switch self {
        case .status(let status): GroupValues(fields: TaskFields(status: status.id.uuidString))
        case .category(let category): GroupValues(fields: TaskFields(category: category))
        case .priority(let priority): Self.values(priority.map { TaskFields(priority: $0) }, or: .priority)
        case .label(let label, let isOn):
            GroupValues(fields: isOn
                ? TaskFields(addLabels: [label.id.uuidString]) : TaskFields(removeLabels: [label.id.uuidString]))
        case .agent(let agent): Self.values(agent.map { TaskFields(agent: $0) }, or: .agent)
        case .project(let project): Self.values(project.map { TaskFields(projectKey: $0.key) }, or: .projectKey)
        case .epic(let epic): Self.values(epic.map { TaskFields(epic: $0.id.uuidString) }, or: .epic)
        case .day(let day):
            Self.values(
                day.map { property == .deadline ? TaskFields(deadline: $0) : TaskFields(plannedDate: $0) },
                or: property == .deadline ? .deadline : .plannedDate)
        default: nil
        }
    }

    /// The fields, or without them what clears `field`.
    private static func values(_ fields: TaskFields?, or field: ClearableTaskField) -> GroupValues {
        fields.map { GroupValues(fields: $0) } ?? GroupValues(clear: [field])
    }
}
