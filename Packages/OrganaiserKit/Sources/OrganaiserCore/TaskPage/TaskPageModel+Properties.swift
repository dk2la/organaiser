extension TaskPageModel {
    /// A menu of the page.
    public enum Menu: Hashable, Sendable {
        case property(EditableProperty)
        /// The one control that reaches everything that is not set.
        case add
        /// The kinds of Relations.
        case relations
        /// The Tasks to link this one to.
        case connection(TaskConnection)
    }

    /// The properties to list: those with a value.
    public var setProperties: [EditableProperty] {
        guard let values else { return [] }
        // One whose menu is open keeps its place, also when its last label is taken off there.
        return EditableProperty.allCases.filter {
            $0.isSet(in: values) || (openMenu == .property($0) && !openedAtAddControl)
        }
    }

    /// The properties "Add" offers.
    public var addableProperties: [EditableProperty] {
        guard let values else { return [] }
        return EditableProperty.allCases.filter { !$0.isSet(in: values) && hasChoices(for: $0) }
    }

    /// The values of the properties, set or not.
    public var values: TaskPropertyValues? { details.map { TaskPropertyValues($0, project: project) } }

    /// Whether the menu of the property has anything to choose from or to remove.
    func offers(_ property: EditableProperty) -> Bool {
        hasChoices(for: property) || setProperties.contains(property)
    }

    /// Without any epic there is nothing to set. Labels are made, and Agents named, in their menus.
    func hasChoices(for property: EditableProperty) -> Bool {
        switch property {
        case .estimate: details?.estimateSettings?.values.isEmpty == false
        case .epic: epics.contains { !$0.state.isClosed }
        case .sprint: !sprints.isEmpty
        case .status, .priority, .labels, .agent, .project, .plannedDate, .deadline: true
        }
    }

    /// The Project the Task is in.
    public var project: Project? {
        projects.first { $0.id == details?.task.projectID }
    }

    /// The Task's earlier keys, e.g. "ORG-3, T-1"; nil when it never had another one.
    public var earlierKeys: String? {
        guard let aliases = details?.task.aliases, !aliases.isEmpty else { return nil }
        return aliases.map(\.description).joined(separator: ", ")
    }

    // MARK: Menus

    /// Whether `menu` opens at the Add control: also for a property that is not listed, which a shortcut can open.
    public func isAtAddControl(_ menu: Menu) -> Bool {
        guard menu != openMenu else { return openedAtAddControl }
        return switch menu {
        case .add, .relations, .connection: true
        case .property(let property): !setProperties.contains(property)
        }
    }

    func menu(_ menu: Menu) -> PropertyMenuModel {
        switch menu {
        case .add: .add(addableProperties, hasParent: parent != nil)
        case .relations: .relations()
        case .connection(let connection): self.menu(connection)
        case .property(let property): self.menu(property)
        }
    }

    private func menu(_ property: EditableProperty) -> PropertyMenuModel {
        let task = details?.task
        return switch property {
        case .status: .status(statuses, withCurrent: details?.status)
        case .priority: .priority(current: task?.priority)
        case .estimate: .estimate(details?.estimateSettings?.values ?? [], current: details?.estimate)
        case .labels: .labels(labels, current: details?.labels ?? [], project: project)
        case .agent: .agent(agents, current: task?.agent)
        case .project: .project(projects, current: project)
        case .epic: .epic(epics, milestones: milestones, current: values?.epic, milestone: values?.milestone)
        case .sprint: .sprint(sprints, current: details?.sprint, in: commands.locale)
        case .plannedDate: .day(.plannedDate, commands: commands, current: task?.plannedDate)
        case .deadline: .day(.deadline, commands: commands, current: task?.deadline)
        }
    }

    /// Carries out what was chosen in the open menu: closes it and saves the value, or goes on to the next step.
    public func choose(_ choice: PropertyChoice) async {
        guard let openMenu else { return }
        switch (openMenu, choice) {
        case (.add, _), (.relations, _):
            goOn(with: choice)
        case (.connection(let connection), .task(let other)):
            self.openMenu = nil
            await connect(connection, to: other?.id)
        case (.property, .newLabel(let new)):
            await makeLabel(new, in: menuContent)
        case (.property(let property), .label):
            await set(property, to: choice)
        case (.property(let property), _):
            self.openMenu = nil
            await set(property, to: choice)
        case (.connection, _):
            self.openMenu = nil
        }
    }

    /// Makes the label and puts it on the Task. The menu stays open and lists it.
    func makeLabel(_ new: NewLabel, in menu: PropertyMenuModel?) async {
        guard let label = await run(new.command) else { return }
        menu?.add(label)
        await set(.labels, to: .label(label, isOn: true))
    }

    /// From "Add" and the kinds of Relations to what was chosen there.
    private func goOn(with choice: PropertyChoice) {
        openMenu = switch choice {
        case .property(let property): .property(property)
        case .relations: .relations
        case .connection(let connection): .connection(connection)
        default: nil
        }
        if case .subtask = choice { isAddingSubtask = true }
        if case .schedule = choice { isScheduling = true }
    }

    /// Gives a property a value, or removes it. Does nothing when the Task has that value.
    public func set( // swiftlint:disable:this cyclomatic_complexity
        _ property: EditableProperty, to choice: PropertyChoice
    ) async {
        guard let task = details?.task else { return }
        switch (property, choice) {
        case (.status, .status(let status)) where status.id != task.statusID:
            await run(MoveTask(task: reference, statusID: status.id))
        case (.priority, .priority(let priority)) where priority != task.priority:
            await run(SetTaskPriority(task: reference, priority: priority))
        case (.estimate, .estimate(let value)) where value?.points != details?.estimate?.points:
            await update(property, to: choice)
        case (.labels, .label): await update(property, to: choice)
        case (.agent, .agent(let agent)) where agent != task.agent: await update(property, to: choice)
        case (.epic, .epic(let epic)) where epic?.id != details?.epic?.id || details?.milestone != nil:
            await update(property, to: choice)
        case (.epic, .milestone(let milestone)) where milestone.id != details?.milestone?.id:
            await update(property, to: choice)
        case (.sprint, .sprint(let sprint)) where sprint?.id != details?.sprint?.id:
            await update(property, to: choice)
        case (.project, .project(let project)) where project?.id != task.projectID:
            await run(MoveTaskToProject(task: reference, projectKey: project?.key))
        case (.plannedDate, .day(let day)) where day != task.plannedDate:
            await run(SetTaskPlannedDate(task: reference, plannedDate: day))
        case (.deadline, .day(let day)) where day != task.deadline:
            await run(SetTaskDeadline(task: reference, deadline: day))
        default:
            break
        }
    }

    private func update(_ property: EditableProperty, to choice: PropertyChoice) async {
        guard let change = choice.change(of: property) else { return }
        await run(UpdateTasks([TaskUpdate(task: reference, fields: change.fields, clear: change.clear)]))
    }
}
