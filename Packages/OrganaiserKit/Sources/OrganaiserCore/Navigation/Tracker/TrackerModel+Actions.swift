import Foundation

/// What the user can do with the Tasks of the open view, from a menu, by swiping or by dragging.
extension TrackerModel {
    /// The actions for a Task in `group`, in sections. It leaves out what would do nothing there.
    public func actions(for task: Task, in group: TaskGroup) -> [[TaskAction]] {
        let steps = TaskAction.Step.allCases.filter { canReorder(task, $0, in: group) }
        let sections: [[TaskAction]] = [
            [.open], EditableProperty.allCases.map(TaskAction.set), steps.map(TaskAction.reorder), [.copyKey],
            [.moveToTrash]
        ]
        return sections.filter { !$0.isEmpty }
    }

    // MARK: Completing

    /// Moves an open Task to the first Completed Status of its set, and a closed one back to the first open one.
    public func toggleCompleted(_ task: Task) async {
        let isClosed = result?.status(of: task)?.category.isClosed ?? false
        await run(MoveTask(task: task.id.uuidString, category: isClosed ? .unstarted : .completed))
    }

    // MARK: Properties

    /// The values `task` can have for a property. Pass the choice to `set(_:to:on:)`.
    public func propertyMenu(_ property: EditableProperty, of task: Task) -> PropertyMenuModel {
        switch property {
        case .status: .status(result?.statuses(for: task) ?? [], withCurrent: result?.status(of: task))
        case .priority: .priority(current: task.priority)
        case .project: .project(projects, current: projects.first { $0.id == task.projectID })
        case .plannedDate: .day(.plannedDate, commands: commands, current: task.plannedDate)
        case .deadline: .day(.deadline, commands: commands, current: task.deadline)
        }
    }

    /// Gives the Tasks the chosen value of a property, or removes it, as one change.
    public func set(_ property: EditableProperty, to choice: PropertyChoice, on tasks: [Task.ID]) async {
        guard !tasks.isEmpty, let values = property.values(for: choice) else { return }
        await run(UpdateTasks(tasks.map {
            TaskUpdate(task: $0.uuidString, fields: values.fields, clear: values.clear)
        }))
    }

    // MARK: The Manual order

    /// Whether the user can put Tasks in another order: only in the Manual order.
    public var canReorder: Bool { (options.settings.query.ordering ?? Choice(.manual)) == Choice(.manual) }

    /// Puts rows of a group at another place in it, given as a list reports a drag. They are there at once; the
    /// returned Task ends when that is stored.
    @discardableResult
    public func moveRows(
        _ rows: IndexSet, to destination: Int, in group: TaskGroup
    ) -> _Concurrency.Task<Void, Never> {
        let moved = rows.filter(group.tasks.indices.contains).map { group.tasks[$0] }
        let before = group.tasks[..<min(destination, group.tasks.count)].filter { !moved.contains($0) }
        let after = group.tasks[min(destination, group.tasks.count)...].filter { !moved.contains($0) }
        let order = before + moved + after
        guard canReorder, !moved.isEmpty, order != group.tasks else { return _Concurrency.Task {} }
        showOrder(order, in: group)
        let command = ReorderTasks(
            moved.map(\.id.uuidString), after: before.last?.id.uuidString,
            before: before.isEmpty ? after.first?.id.uuidString : nil)
        return _Concurrency.Task { await run(command) }
    }

    /// Whether the step leads to another place in `group`.
    public func canReorder(_ task: Task, _ step: TaskAction.Step, in group: TaskGroup) -> Bool {
        guard canReorder, let index = group.tasks.firstIndex(where: { $0.id == task.id }) else { return false }
        return switch step {
        case .up, .top: index > 0
        case .down, .bottom: index < group.tasks.count - 1
        }
    }

    public func reorder(_ task: Task, _ step: TaskAction.Step, in group: TaskGroup) async {
        guard canReorder(task, step, in: group),
              let index = group.tasks.firstIndex(where: { $0.id == task.id }) else { return }
        let destination = switch step {
        case .up: index - 1
        case .down: index + 2
        case .top: 0
        case .bottom: group.tasks.count
        }
        await moveRows(IndexSet(integer: index), to: destination, in: group).value
    }
}

extension EditableProperty {
    /// What a choice in the property's menu changes on a Task; nil for a choice of another menu.
    func values(for choice: PropertyChoice) -> GroupValues? {
        switch (self, choice) {
        case (.status, .status(let status)): GroupValues(fields: TaskFields(status: status.id.uuidString))
        case (.priority, .priority(let priority?)): GroupValues(fields: TaskFields(priority: priority))
        case (.priority, .priority(nil)): GroupValues(clear: [.priority])
        case (.project, .project(let project?)): GroupValues(fields: TaskFields(projectKey: project.key))
        case (.project, .project(nil)): GroupValues(clear: [.projectKey])
        case (.plannedDate, .day(let day?)): GroupValues(fields: TaskFields(plannedDate: day))
        case (.plannedDate, .day(nil)): GroupValues(clear: [.plannedDate])
        case (.deadline, .day(let day?)): GroupValues(fields: TaskFields(deadline: day))
        case (.deadline, .day(nil)): GroupValues(clear: [.deadline])
        default: nil
        }
    }
}
