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

    /// nil when there is nothing to change.
    func valueMenu(for property: EditableProperty) async -> ValueMenu? {
        await settle()  // An earlier change may give the Tasks other values.
        if let page = activePage {
            return ValueMenu(property: property, content: page.menu(.property(property)), page: page, tasks: [])
        }
        let tasks = navigator.openTask == nil ? tasks(target(on: nil)) : []
        guard !tasks.isEmpty, let content = await content(for: property, of: tasks) else { return nil }
        if tasks.count > 1 { content.prompt = Self.prompt(for: property, count: tasks.count) }
        return ValueMenu(property: property, content: content, page: nil, tasks: tasks)
    }

    /// Gives the Tasks of `menu` what was chosen in it.
    func choose(_ choice: PropertyChoice, in menu: ValueMenu) {
        if let page = menu.page {
            enqueue { await page.set(menu.property, to: choice) }
        } else {
            change(menu.property, of: menu.tasks, to: choice)
        }
    }

    /// Opens the menu of `property`: on the page the user looks at, otherwise next to the row for the target Tasks.
    func openMenu(for property: EditableProperty, on row: Row?) -> Bool {
        if row == nil {
            if let page = activePage {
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
            let tasks = self.tasks(tasks)
            guard !tasks.isEmpty, let content = await content(for: property, of: tasks), isOpeningMenu else { return }
            if tasks.count > 1 { content.prompt = Self.prompt(for: property, count: tasks.count) }
            menu = OpenMenu(property: property, tasks: tasks, row: row, content: content)
        }
        return true
    }

    /// Says how many Tasks change: the menu can stand next to one that is not selected.
    private static func prompt(for property: EditableProperty, count: Int) -> String {
        switch property {
        case .status: "Change Status of \(count) Tasks…"
        case .project: "Move \(count) Tasks to Project…"
        case .priority, .plannedDate, .deadline: "Set \(property.name) of \(count) Tasks…"
        }
    }

    /// The highlighted row; without one the first of the Tasks, which then is highlighted.
    private func menuRow(for tasks: [Task.ID]) -> Row? {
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
        self.menu = nil
        change(menu.property, of: menu.tasks, to: choice)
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

    private func has(_ choice: PropertyChoice, _ task: Task, _ property: EditableProperty) -> Bool {
        switch choice {
        case .status(let status): task.statusID == status.id
        case .category: false  // The command leaves the ones in the category alone.
        case .priority(let priority): task.priority == priority
        case .project(let project): task.projectID == project?.id
        case .day(let day): (property == .deadline ? task.deadline : task.plannedDate) == day
        case .property, .schedule: true
        }
    }

    private func content(for property: EditableProperty, of tasks: [Task]) async -> PropertyMenuModel? {
        switch property {
        case .status: await statusMenu(of: tasks)
        case .priority: .priority(values: Set(tasks.map(\.priority)))
        case .project: .project(tracker.projects, values: Set(tasks.map(\.projectID)))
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
}

extension PropertyChoice {
    /// What sets the property to the choice; nil for one that is not a value.
    func change(of property: EditableProperty) -> GroupValues? {
        switch self {
        case .status(let status): GroupValues(fields: TaskFields(status: status.id.uuidString))
        case .category(let category): GroupValues(fields: TaskFields(category: category))
        case .priority(let priority?): GroupValues(fields: TaskFields(priority: priority))
        case .priority(nil): GroupValues(clear: [.priority])
        case .project(let project?): GroupValues(fields: TaskFields(projectKey: project.key))
        case .project(nil): GroupValues(clear: [.projectKey])
        case .day(let day?):
            GroupValues(fields: property == .deadline ? TaskFields(deadline: day) : TaskFields(plannedDate: day))
        case .day(nil): GroupValues(clear: [property == .deadline ? .deadline : .plannedDate])
        case .property, .schedule: nil
        }
    }
}
