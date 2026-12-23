/// Dragging Tasks to another place or into another group of the list or board. The views only say where the pointer is
/// and draw `dropMark`; everything a drag does can also be done with the keys: `move` for the place, the property menus
/// for the group.
extension TaskActionsModel {
    /// What a drop would do.
    private struct Drop {
        var mark: DropMark.Kind
        /// nil when it changes nothing.
        var command: (any Command)?
    }

    /// Whether Tasks can be dragged here. Search results have no groups to drop them on.
    public var canDrag: Bool { !search.isSearching }

    /// How many Tasks go when the user drags `row`.
    public func dragCount(from row: Row) -> Int { target(on: row).count }

    /// The user begins to drag a row: with a selected one goes the whole selection. Returns the Tasks;
    /// none when there is nothing to drag.
    @discardableResult
    public func startDrag(_ row: Row) -> [Task] {
        update()
        cancelDrag()
        guard canDrag else { return [] }
        closeMenu()
        let tasks = tasks(target(on: row))
        guard !tasks.isEmpty else { return [] }
        let source = tracker.groups.flatMap(\.parts).first { $0.id == row.group }
        drag = TaskDrag(tasks: tasks, label: source.flatMap(label))
        return tasks
    }

    /// The pointer is over `area` now, in the lower half of it or not. False when a drop there is refused.
    @discardableResult
    public func dragOver(_ area: DropArea, inLowerHalf isLower: Bool = false) -> Bool {
        dropArea = area
        isInLowerHalf = isLower
        guard let drag else { return false }
        let drop = drop(of: drag, on: area, inLowerHalf: isLower)
        let mark = drop.map { DropMark(area: area, kind: $0.mark) }
        if mark != dropMark { dropMark = mark }
        if case .refused = mark?.kind { return false }
        // Without a mark yet the answer of the command layer is on its way.
        return true
    }

    /// The pointer left `area`. It may be over the next one already.
    public func dragLeft(_ area: DropArea) {
        guard dropArea == area else { return }
        dropArea = nil
        dropMark = nil
    }

    public func cancelDrag() {
        drag = nil
        dropArea = nil
        dropMark = nil
    }

    /// Drops the Tasks on `area` as one change. False when it is refused.
    @discardableResult
    public func drop(on area: DropArea, inLowerHalf isLower: Bool = false) -> Bool {
        defer { cancelDrag() }
        guard dragOver(area, inLowerHalf: isLower), let drag else { return false }
        if let command = drop(of: drag, on: area, inLowerHalf: isLower, waits: false)?.command {
            enqueue { [self] in await run(command) }
        }
        return true
    }

    // MARK: What a drop does

    /// - Parameter waits: whether the answer of the command layer has to be there; otherwise it refuses by failing.
    private func drop(
        of drag: TaskDrag, on area: DropArea, inLowerHalf isLower: Bool, waits: Bool = true
    ) -> Drop? {
        let part = area.part
        let isHere = contains(part, drag)
        var values = GroupValues()
        if !isHere {
            guard let wanted = part.values(projects: tracker.projects) else {
                return Drop(mark: .refused(refusal(of: part)))
            }
            values = without(drag.label, movedTo: part, wanted)
            if let reason = refusal(of: drag.tasks, movedTo: part, values) { return Drop(mark: .refused(reason)) }
            switch verdict(on: part, values) {
            case .refused(let reason): return Drop(mark: .refused(reason))
            case .pending where waits: return nil
            case .pending, .accepted: break
            }
        }
        return drop(of: drag, on: area, inLowerHalf: isLower, setting: isHere ? nil : values)
    }

    /// What an accepted drop does.
    /// - Parameter new: what the group gives the Tasks; nil when they are of this group already.
    private func drop(
        of drag: TaskDrag, on area: DropArea, inLowerHalf isLower: Bool, setting new: GroupValues?
    ) -> Drop {
        let part = area.part
        let isHere = new == nil
        let values = new ?? GroupValues()
        let change = UpdateTasks(drag.tasks.map {
            TaskUpdate(task: $0.id.uuidString, fields: values.fields, clear: values.clear)
        })
        // A divided group decides itself which of its parts a Task gets into.
        guard part.subgroup != nil || part.group.subgroups == nil else {
            return isHere ? Drop(mark: .anywhere) : Drop(mark: .anywhere, command: change)
        }
        let moved = canReorder ? drag.tasks.filter { isOpen($0, in: part, stays: isHere) } : []
        guard !moved.isEmpty else {
            guard isHere else { return Drop(mark: .anywhere, command: change) }
            return Drop(mark: .refused(orderingObstacle ?? Self.closedTasksHaveNoOrder))
        }
        let place = place(of: area, inLowerHalf: isLower, without: moved)
        let mark = place.mark
        guard place.after != nil || place.before != nil else {
            return isHere ? Drop(mark: mark) : Drop(mark: mark, command: change)
        }
        if isHere, place.isSame { return Drop(mark: mark) }
        return Drop(mark: mark, command: ReorderTasks(
            (isHere ? moved : drag.tasks).map(\.id.uuidString), after: place.after?.uuidString,
            before: place.after == nil ? place.before?.uuidString : nil,
            set: new?.fields, clear: values.clear.isEmpty ? nil : values.clear))
    }

    /// Where the pointer is between the open Tasks of a part, which are in the Manual order; closed ones follow them.
    private struct Place {
        var mark: DropMark.Kind
        /// The nearest Tasks that are not dragged.
        var after: Task.ID?
        var before: Task.ID?
        /// Whether the dragged Tasks, if they are of this part, are there already.
        var isSame: Bool
    }

    private func place(of area: DropArea, inLowerHalf isLower: Bool, without moved: [Task]) -> Place {
        let all = area.part.tasks
        let open = all.prefix { status(of: $0)?.category.isClosed != true }.map(\.id)
        let index = switch area.spot {
        case .header: 0
        case .rest: open.count
        case .row(let task): min((all.firstIndex { $0.id == task } ?? all.count) + (isLower ? 1 : 0), open.count)
        }
        let mark: DropMark.Kind = if all.indices.contains(index) {
            .above(all[index].id)
        } else {
            all.last.map { .below($0.id) } ?? .first
        }
        let ids = Set(moved.map(\.id))
        let above = open[..<index].filter { !ids.contains($0) }
        let below = open[index...].filter { !ids.contains($0) }
        return Place(
            mark: mark, after: above.last, before: below.first,
            isSame: above + open.filter(ids.contains) + below == open)
    }

    /// Whether all the Tasks are in `part` already, so that a drop can only change their order.
    private func contains(_ part: GroupPart, _ drag: TaskDrag) -> Bool {
        let own = Set((part.subgroup?.tasks ?? part.group.allTasks).map(\.id))
        guard drag.tasks.allSatisfy({ own.contains($0.id) }) else { return false }
        // From one of its labels to another a Task loses the first.
        return drag.label == nil || !isDivided(part, by: .label) || label(of: part) == drag.label
    }

    /// Whether `task` has a place in the Manual order that shows, once it is in `part`.
    private func isOpen(_ task: Task, in part: GroupPart, stays: Bool) -> Bool {
        let category = [part.group, part.subgroup].lazy.compactMap { $0 }
            .compactMap { self.tracker.result?.category(of: $0) }.first
        if !stays, let category { return !category.isClosed }
        return status(of: task)?.category.isClosed != true
    }

    // MARK: Labels

    private func isDivided(_ part: GroupPart, by property: TaskProperty) -> Bool {
        part.group.property == property || part.subgroup?.property == property
    }

    private func label(of part: GroupPart) -> String? {
        [part.group, part.subgroup].compactMap { $0 }.first { $0.property == .label }?.value
    }

    /// `values`, which also take away the label of the group the drag began in when `part` is for another label.
    private func without(_ label: String?, movedTo part: GroupPart, _ values: GroupValues) -> GroupValues {
        var values = values
        // The group without a label takes them all away.
        if let label, let new = self.label(of: part), new != label { values.fields.removeLabels = [label] }
        return values
    }

    // MARK: Refusing

    /// Why no Task gets into a group that stands for no value.
    private func refusal(of part: GroupPart) -> String {
        isDivided(part, by: .today)
            ? "Today groups Tasks by their dates and Status. Change those instead."
            : "Tasks cannot be moved into this group."
    }

    /// What can be said at once, in the words of the user. The rest is up to the commands: see `verdict`.
    private func refusal(of tasks: [Task], movedTo part: GroupPart, _ values: GroupValues) -> String? {
        guard let result = tracker.result else { return nil }
        for group in [part.group, part.subgroup].compactMap({ $0 }) {
            if result.status(of: group)?.isDuplicate == true {
                return "Only a duplicate of another Task gets this Status. Mark the Task as a duplicate instead."
            }
            if let sprint = result.sprint(of: group), sprint.phase == .past,
               tasks.contains(where: { status(of: $0)?.category.isClosed != true }) {
                return "\(group.name) is over, so it takes no open Tasks."
            }
            guard let owner = owner(of: group, in: result) else { continue }
            let target = values.fields.projectKey.flatMap { key in tracker.projects.first { $0.key == key }?.id }
            let leaves = values.clear.contains(.projectKey)
            let strangers = tasks.filter { (leaves ? nil : target ?? $0.projectID) != owner }
            guard let first = strangers.first else { continue }
            let project = tracker.projects.first { $0.id == owner }?.name ?? "another Project"
            let who = tasks.count == 1 ? "This Task is not." : strangers.count == tasks.count
                ? "These Tasks are not." : strangers.count == 1
                ? "\(first.key) is not." : "\(strangers.count) of the Tasks are not."
            return "This group is for Tasks of \(project). \(who)"
        }
        return nil
    }

    /// The Project whose Tasks alone can be in `group`; nil when any can.
    private func owner(of group: TaskGroup, in result: ViewResult) -> Project.ID? {
        switch group.property {
        case .epic: return result.epics.first { $0.id.uuidString == group.value }?.projectID
        case .milestone:
            let epic = result.milestones.first { $0.id.uuidString == group.value }?.epicID
            return result.epics.first { $0.id == epic }?.projectID
        case .label: return result.labels.first { $0.id.uuidString == group.value }?.projectID
        default: return result.sprint(of: group)?.projectID
        }
    }

    /// What the command layer says to the change; asks it the first time the drag is over `part`.
    private func verdict(on part: GroupPart, _ values: GroupValues) -> TaskDrag.Verdict {
        if let known = drag?.verdicts[part.id] { return known }
        guard let tasks = drag?.tasks else { return .pending }
        drag?.verdicts[part.id] = .pending
        let change = UpdateTasks(tasks.map {
            TaskUpdate(task: $0.id.uuidString, fields: values.fields, clear: values.clear)
        })
        enqueue { [self] in
            let problem = await tracker.commands.problem(with: change, as: .user)
            // Another drag may have begun meanwhile.
            guard drag?.tasks == tasks, drag?.verdicts[part.id] == .pending else { return }
            drag?.verdicts[part.id] = problem.map { .refused($0.message(forOne: tasks.count == 1)) } ?? .accepted
            answered(for: part)
        }
        return .pending
    }

    /// Shows the answer if the pointer still waits for it there.
    private func answered(for part: GroupPart) {
        guard let area = dropArea, area.part.id == part.id else { return }
        dragOver(area, inLowerHalf: isInLowerHalf)
    }
}
