extension TaskPageModel {
    /// A menu of the page.
    public enum Menu: Hashable, Sendable {
        case property(EditableProperty)
        /// The one control that reaches everything that is not set.
        case add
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

    /// Without any label, Agent or epic there is nothing to set.
    private func hasChoices(for property: EditableProperty) -> Bool {
        switch property {
        case .estimate: details?.estimateSettings?.values.isEmpty == false
        case .labels: !labels.isEmpty
        case .agent: !agents.isEmpty
        case .epic: epics.contains { !$0.state.isClosed }
        case .sprint: !sprints.isEmpty
        case .status, .priority, .project, .plannedDate, .deadline: true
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
        case .add: true
        case .property(let property): !setProperties.contains(property)
        }
    }

    // swiftlint:disable:next cyclomatic_complexity
    func menu(_ menu: Menu) -> PropertyMenuModel {
        let task = details?.task
        return switch menu {
        case .add: .add(addableProperties)
        case .property(.status): .status(statuses, withCurrent: details?.status)
        case .property(.priority): .priority(current: task?.priority)
        case .property(.estimate): .estimate(details?.estimateSettings?.values ?? [], current: details?.estimate)
        case .property(.labels): .labels(labels, current: details?.labels ?? [])
        case .property(.agent): .agent(agents, current: task?.agent)
        case .property(.project): .project(projects, current: project)
        case .property(.epic):
            .epic(epics, milestones: milestones, current: values?.epic, milestone: values?.milestone)
        case .property(.sprint): .sprint(sprints, current: details?.sprint, in: commands.locale)
        case .property(.plannedDate): .day(.plannedDate, commands: commands, current: task?.plannedDate)
        case .property(.deadline): .day(.deadline, commands: commands, current: task?.deadline)
        }
    }

    /// Carries out what was chosen in the open menu: closes it and saves the value, or goes on to the next step.
    public func choose(_ choice: PropertyChoice) async {
        guard let openMenu else { return }
        switch (openMenu, choice) {
        case (.add, .property(let property)):
            self.openMenu = .property(property)
        case (.add, .schedule):
            self.openMenu = nil
            isScheduling = true
        case (.property(let property), .label):
            await set(property, to: choice)
        case (.property(let property), _):
            self.openMenu = nil
            await set(property, to: choice)
        case (.add, _):
            self.openMenu = nil
        }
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
