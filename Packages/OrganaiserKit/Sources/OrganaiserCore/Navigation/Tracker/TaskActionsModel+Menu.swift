/// The property menus over the list and board, and their values in the command palette.
extension TaskActionsModel {
    /// The values of a property for the Tasks the actions are for now, to be shown somewhere else than at the Tasks.
    struct ValueMenu {
        let property: EditableProperty
        let content: PropertyMenuModel
        /// Changes the Task of this page; nil changes `tasks`.
        fileprivate let page: TaskPageModel?
        fileprivate let tasks: [Task]
    }

    /// nil when there is nothing to change or to choose; `notice` says so then.
    func valueMenu(for property: EditableProperty) async -> ValueMenu? {
        await settle()  // An earlier change may give the Tasks other values.
        if let page = activePage {
            guard page.offers(property) else {
                notice = Self.nothingToChoose(for: property)
                return nil
            }
            return ValueMenu(property: property, content: page.menu(.property(property)), page: page, tasks: [])
        }
        let tasks = navigator.openTask == nil ? tasks(target(on: nil)) : []
        guard !tasks.isEmpty, let content = await content(for: property, of: tasks) else { return nil }
        if tasks.count > 1 { content.prompt = Self.prompt(for: property, count: tasks.count) }
        return ValueMenu(property: property, content: content, page: nil, tasks: tasks)
    }

    /// Gives the Tasks of `menu` what was chosen in it.
    func choose(_ choice: PropertyChoice, in menu: ValueMenu) {
        if case .newLabel(let new) = choice {
            guard let page = menu.page else { return makeLabel(new, for: menu.tasks, in: menu.content) }
            enqueue { await page.makeLabel(new, in: menu.content) }
        } else if let page = menu.page {
            enqueue { await page.set(menu.property, to: choice) }
        } else {
            change(menu.property, of: menu.tasks, to: choice)
        }
    }

    /// Opens the menu of `property`: on the page the user looks at, otherwise next to the row for the target Tasks.
    func openMenu(for property: EditableProperty, on row: Row?) -> Bool {
        if row == nil {
            if let page = activePage {
                guard page.offers(property) else {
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
        closeViewMenus()
        isOpeningMenu = true
        enqueue { [self] in
            defer { isOpeningMenu = false }
            // Looked up now: an earlier change may have given them other values.
            let tasks = self.tasks(tasks)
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
        case .priority, .estimate, .labels, .agent, .epic, .sprint, .plannedDate, .deadline:
            "Set \(property.name) of \(count) Tasks…"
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

    /// Gives the Tasks of the open menu what was chosen in it.
    public func choose(_ choice: PropertyChoice) {
        guard let menu else { return }
        guard case .property(let property) = menu.purpose else {
            self.menu = nil
            if case .connection(let connection) = menu.purpose { connect(connection, menu.tasks, to: choice) }
            return
        }
        if case .newLabel(let new) = choice { return makeLabel(new, for: menu.tasks, in: menu.content) }
        if case .label = choice {} else { self.menu = nil }  // The menu of labels stays for more.
        change(property, of: menu.tasks, to: choice)
    }

    /// Changes the Tasks as one change. Those that have the value already stay as they are, and those that
    /// disappeared meanwhile are left out: with them the command would change none.
    private func change(_ property: EditableProperty, of tasks: [Task], to choice: PropertyChoice) {
        guard let change = choice.change(of: property) else { return }
        enqueue { [self] in
            let changed = self.tasks(tasks.map(\.id)).filter { !has(choice, $0, property) }
            guard !changed.isEmpty else { return }
            await run(UpdateTasks(changed.map {
                TaskUpdate(task: $0.id.uuidString, fields: change.fields, clear: change.clear)
            }))
        }
    }

    /// Makes the label and puts it on the Tasks. The menu stays open and lists it.
    private func makeLabel(_ new: NewLabel, for tasks: [Task], in menu: PropertyMenuModel) {
        enqueue { [self] in
            do {
                let label = try await tracker.commands.execute(new.command, as: .user)
                menu.add(label)
                await run(UpdateTasks(self.tasks(tasks.map(\.id)).map {
                    TaskUpdate(task: $0.id.uuidString, fields: TaskFields(addLabels: [label.id.uuidString]))
                }))
            } catch {
                tracker.errorMessage = error.localizedDescription
            }
        }
    }

    // swiftlint:disable:next cyclomatic_complexity
    private func has(_ choice: PropertyChoice, _ task: Task, _ property: EditableProperty) -> Bool {
        switch choice {
        case .status(let status): task.statusID == status.id
        case .category: false  // The command leaves the ones in the category alone.
        case .priority(let priority): task.priority == priority
        case .estimate(let value): task.estimate == value?.points
        case .project(let project): task.projectID == project?.id
        // The menu stayed open, so the Tasks may have changed since.
        case .label, .newLabel: false
        case .agent(let agent): task.agent == agent
        case .epic(let epic): task.epicID == epic?.id && task.milestoneID == nil
        case .milestone(let milestone): task.milestoneID == milestone.id
        case .sprint(let sprint): task.sprintID == sprint?.id
        case .day(let day): (property == .deadline ? task.deadline : task.plannedDate) == day
        default: true
        }
    }

    private func content(for property: EditableProperty, of tasks: [Task]) async -> PropertyMenuModel? {
        switch property {
        case .status: await statusMenu(of: tasks)
        case .priority: .priority(values: Set(tasks.map(\.priority)))
        case .project: .project(tracker.projects, values: Set(tasks.map(\.projectID)))
        case .estimate: await estimateMenu(of: tasks)
        case .labels: await labelMenu(of: tasks)
        case .agent: await agentMenu(of: tasks)
        case .epic: await epicMenu(of: tasks)
        case .sprint: await sprintMenu(of: tasks)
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
            let statuses = try await tracker.commands.execute(ListStatuses(projectKey: key), as: .user)
            return .status(statuses, withCurrent: current.count == 1 ? current.first : nil)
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

    /// The values that all the Tasks can have.
    private func estimateMenu(of tasks: [Task]) async -> PropertyMenuModel? {
        let settings = tasks.map { task in tracker.projects.first { $0.id == task.projectID }?.estimateSettings }
        guard !settings.contains(nil) else {
            notice = tasks.count > 1
                ? "Not every one of these Tasks is in a Project with estimates." : Self.nothingToChoose(for: .estimate)
            return nil
        }
        let used = settings.compactMap(\.self)
        let values = used.sharedValues
        guard !values.isEmpty else {
            notice = "The Projects of these Tasks have no estimate in common."
            return nil
        }
        let current = zip(tasks, used).map { task, settings in
            task.estimate.map { points in values.first { $0.points == points } ?? settings.value(of: points) }
        }
        return .estimate(values, current: Set(current))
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
            let milestones = try await tracker.commands.milestones(of: project)
            let values = Set(tasks.map { task in
                let epic = epics.first { $0.id == task.epicID }?.id
                return PropertyMenuModel.EpicPlace(
                    epic: epic, milestone: milestones.first { $0.id == task.milestoneID && $0.epicID == epic }?.id)
            })
            return epics.contains { epic in !epic.state.isClosed || values.contains { $0.epic == epic.id } }
                ? .epic(epics, milestones: milestones, values: values) : nil
        }
    }

    private func sprintMenu(of tasks: [Task]) async -> PropertyMenuModel? {
        guard let project = sharedProject(of: tasks) else {
            notice = tasks.count > 1
                ? "Only Tasks of the same Project can be in a sprint." : Self.nothingToChoose(for: .sprint)
            return nil
        }
        return await menu(for: .sprint) { () async throws(CommandError) in
            let sprints = try await tracker.commands.sprints(of: project)
            return sprints.isEmpty
                ? nil : .sprint(sprints, values: Set(tasks.map(\.sprintID)), in: tracker.commands.locale)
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
        case .estimate: "The Task is not in a Project with estimates."
        case .epic: "The Project has no open epics."
        case .sprint: "The Task is not in a Project with sprints."
        case .status, .priority, .labels, .agent, .project, .plannedDate, .deadline: "There is nothing to choose from."
        }
    }

    /// The properties to offer in the menu of a Task: the epic and the sprint only where they are in use.
    public func properties(for task: Task.ID) -> [EditableProperty] {
        let projectID = self.task(task)?.projectID
        return EditableProperty.allCases.filter { property in
            switch property {
            case .estimate: self.task(task).flatMap { tracker.result?.estimateSettings(for: $0) } != nil
            case .epic: tracker.result?.epics.contains { $0.projectID == projectID && !$0.state.isClosed } == true
            case .sprint: projectID.map(tracker.usesSprints) ?? false
            case .status, .priority, .labels, .agent, .project, .plannedDate, .deadline: true
            }
        }
    }
}

extension PropertyChoice {
    /// What sets the property to the choice; nil for one that is not a value.
    func change(of property: EditableProperty) -> GroupValues? { // swiftlint:disable:this cyclomatic_complexity
        switch self {
        case .status(let status): GroupValues(fields: TaskFields(status: status.id.uuidString))
        case .category(let category): GroupValues(fields: TaskFields(category: category))
        case .priority(let priority): Self.values(priority.map { TaskFields(priority: $0) }, or: .priority)
        case .estimate(let value): Self.values(value.map { TaskFields(estimate: $0.points) }, or: .estimate)
        case .label(let label, let isOn):
            GroupValues(fields: isOn
                ? TaskFields(addLabels: [label.id.uuidString]) : TaskFields(removeLabels: [label.id.uuidString]))
        case .agent(let agent): Self.values(agent.map { TaskFields(agent: $0) }, or: .agent)
        case .project(let project): Self.values(project.map { TaskFields(projectKey: $0.key) }, or: .projectKey)
        case .epic(let epic?): GroupValues(fields: TaskFields(epic: epic.id.uuidString), clear: [.milestone])
        case .epic(nil): GroupValues(clear: [.epic])
        case .milestone(let milestone): GroupValues(fields: TaskFields(milestone: milestone.id.uuidString))
        case .sprint(let sprint): Self.values(sprint.map { TaskFields(sprint: $0.id.uuidString) }, or: .sprint)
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
