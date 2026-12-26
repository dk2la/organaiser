/// Each Project has its own set of Statuses, and so do the Tasks without a Project.
///
/// Earlier versions had one shared set. It is now the set for Tasks without a Project, and a Project without
/// Statuses gets a copy of it. The ids of the copies are derived (`Status.copyID`), so this device can work out
/// the copies, and the copy a Task belongs in, from the stored records whenever they are loaded or merged:
///
/// - Tasks are not saved for that. A device that was offline would otherwise overwrite newer changes to them.
/// - The copies stay unsaved (`unsavedStatuses`) and are worked out anew with every merge until this device has
///   everything from iCloud: the shared set or the Project's own Statuses may still be on their way. They are
///   saved then, or when an Actor changes the shared set or the Project's set, from when on they differ.
/// - A Project with any stored Status has its set: nothing is copied into it again, so a Status the user deleted
///   does not come back.
extension TrackerState {
    // MARK: Reading

    /// The set of Statuses of a Project, or of the Tasks without one, in board order: by category, then position.
    /// The reserved Status Duplicate is not among them (see `shownStatuses(of:)`).
    public func statuses(of projectID: Project.ID?) -> [Status] {
        let duplicate = Status.duplicateID(of: projectID)
        return Self.ordered(statuses.values.filter { $0.projectID == projectID && $0.id != duplicate })
    }

    /// The Statuses of `category` in the set, in order.
    func statuses(in category: StatusCategory, of projectID: Project.ID?) -> [Status] {
        statuses(of: projectID).filter { $0.category == category }
    }

    /// The first Backlog Status of the set, where its new Tasks land.
    func backlog(of projectID: Project.ID?) throws(CommandError) -> Status {
        guard let status = statuses(in: .backlog, of: projectID).first else { throw .notFound("The Backlog Status") }
        return status
    }

    private static func ordered(_ statuses: [Status]) -> [Status] {
        statuses.sorted {
            ($0.category, $0.position, $0.name, $0.id.uuidString)
                < ($1.category, $1.position, $1.name, $1.id.uuidString)
        }
    }

    /// The Status to show for `task`; nil when it is unknown. While data is still arriving a Task can be in a
    /// Status of another set: then it is the one it would get in its own set.
    func status(of task: Task) -> Status? {
        guard let status = statuses[task.statusID] ?? originalOfMissingCopy(in: task) else { return nil }
        let owner = statusOwner(of: task)
        if status.projectID == owner { return status }
        return status.isDuplicate ? .duplicate(of: owner) : statuses(of: owner).counterpart(of: status) ?? status
    }

    /// The Status that `task` is in a missing copy of. While Statuses lack their Project (data an earlier version
    /// fetched) those of a Project look shared, and a Task changed then is saved in a copy.
    private func originalOfMissingCopy(in task: Task) -> Status? {
        guard statuses[task.statusID] == nil, let owner = statusOwner(of: task) else { return nil }
        return statuses.values.first { Status.copyID(of: $0.id, in: owner) == task.statusID }
    }

    /// The Project whose Statuses `task` uses: its Project, unless that no longer exists.
    private func statusOwner(of task: Task) -> Project.ID? {
        task.projectID.flatMap { projects[$0]?.id }
    }

    /// Tasks in a Status of another set.
    var tasksInForeignStatuses: [Task] {
        tasks.values.filter { task in
            statuses[task.statusID].map { $0.projectID != statusOwner(of: task) } ?? false
        }
    }

    // MARK: Migration

    /// Forgets the unsaved Statuses, so that records from another device can take their place.
    mutating func forgetUnsavedStatuses() {
        for id in unsavedStatuses { statuses[id] = nil }
        unsavedStatuses = []
    }

    /// Gives a Project without Statuses a copy of the shared set, and every category of a Project's set at least
    /// one Status.
    mutating func completeStatusesOfProjects() {
        // Duplicate can arrive before the rest of its set, and is only made where it is needed.
        let sets = Dictionary(grouping: statuses.values.filter { !$0.isDuplicate }, by: \.projectID)
        for projectID in projects.keys {
            let own = sets[projectID] ?? []
            let present = Set(own.map(\.category))
            let missing = StatusCategory.allCases.filter { !present.contains($0) }
            guard !missing.isEmpty else { continue }
            let added = own.isEmpty
                ? (sets[nil] ?? []).map { $0.copied(to: projectID) }
                : missing.map { Status.defaultStatus(in: $0, of: projectID, besides: statuses) }
            for status in added {
                statuses[status.id] = status
                unsavedStatuses.insert(status.id)
            }
        }
    }

    /// Tasks of a Project that are in a Status of the shared set move to its copy, and those in a missing copy of
    /// one of the Project's own Statuses to that Status.
    mutating func moveTasksToStatusesOfTheirProject() {
        var copies: [Project.ID: [Status.ID: Status.ID]] = [:]
        for task in tasks.values {
            guard let projectID = task.projectID, statuses[task.statusID]?.projectID != projectID else { continue }
            let copy = copies[projectID]?[task.statusID] ?? Status.copyID(of: task.statusID, in: projectID)
            copies[projectID, default: [:]][task.statusID] = copy
            if statuses[copy]?.projectID == projectID {
                tasks[task.id]?.statusID = copy
            } else if let original = originalOfMissingCopy(in: task), original.projectID == projectID {
                tasks[task.id]?.statusID = original.id
            }
        }
    }

    // MARK: Saving

    /// The unsaved Statuses to save, now that all records are here.
    mutating func takeUnsavedStatuses() -> [TrackerChange] {
        let unsaved = Self.ordered(unsavedStatuses.compactMap { statuses[$0] })
        unsavedStatuses = []
        return unsaved.map { .saveProvisional(.status($0)) }
    }

    /// The unsaved Statuses to save before `changes`: those of the sets it changes. After a change of the shared
    /// set all of them, because the copies no longer follow from it.
    func unsavedStatuses(before changes: [RecordChange]) -> [Status] {
        guard !unsavedStatuses.isEmpty else { return [] }
        let changed = changes.compactMap { ($0.after ?? $0.before)?.status }.filter { !$0.isDuplicate }
        guard !changed.isEmpty else { return [] }
        let sets = Set(changed.map(\.projectID))
        let deleted = Set(changes.filter { $0.after == nil }.compactMap { $0.before?.status?.id })
        return Self.ordered(unsavedStatuses.subtracting(deleted).compactMap { statuses[$0] })
            .filter { sets.contains(nil) || sets.contains($0.projectID) }
    }

    // MARK: Repair

    /// Tasks whose Status is gone or belongs to another set, once everything has arrived (before that the Status
    /// may just not be here yet). Returns the changed records.
    ///
    /// - A Status of the shared set that the Project never had, say one made on a device with an earlier version
    ///   after the Project got its set: it is copied into the Project's set, so the Task keeps its Status.
    ///   The same when the user deleted it from the shared set before the Project reached this device.
    /// - A Task in the Duplicate of another set moves to that of its own.
    /// - Otherwise the Task moves to the Status with the same name and category in its set, or the first one of
    ///   the category. The category of a Status that is gone is not known any more: then the Task moves to
    ///   Backlog, or to the first Completed or Canceled Status when it is closed.
    mutating func moveTasksOutOfUnknownStatuses() -> [TrackerRecord] {
        var changed: [TrackerRecord] = []
        let misplaced = tasks.values.filter { statuses[$0.statusID] == nil } + tasksInForeignStatuses
        for var task in misplaced.sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
            let owner = statusOwner(of: task)
            if statuses[task.statusID]?.isDuplicate ?? false {
                let duplicate = requireDuplicate(of: owner)
                tasks[task.id]?.statusID = duplicate.id
                task.statusID = duplicate.id
                changed += [.status(duplicate), .task(task)]
                continue
            }
            let original = statuses[task.statusID] ?? owner.flatMap { originalStatus(of: task, in: $0) }
            if let owner, let original, let copy = missingCopy(of: original, in: owner) {
                statuses[copy.id] = copy
                changed.append(.status(copy))
                tasks[task.id]?.statusID = copy.id
                continue
            }
            let category: StatusCategory =
                if task.doneAt != nil { .completed } else if task.canceledAt != nil { .canceled } else { .backlog }
            let own = statuses(of: owner)
            guard let status = original.flatMap(own.counterpart(of:)) ?? own.first(where: { $0.category == category })
            else { continue }
            task.statusID = status.id
            tasks[task.id] = task
            changed.append(.task(task))
        }
        return changed
    }

    /// The Status a Task of a Project was in, when it is not in any set (any more): the one its Status is, or
    /// should have become, a copy of, or the deleted Status itself as the Activity log has it.
    private func originalStatus(of task: Task, in projectID: Project.ID) -> Status? {
        let isOriginal = { (status: Status) in
            status.id == task.statusID
                || status.projectID == nil && Status.copyID(of: status.id, in: projectID) == task.statusID
        }
        return statuses(of: nil).first(where: isOriginal) ?? deletedStatuses.last(where: isOriginal)
    }

    /// The Statuses that were deleted, as they were then, the latest deletion last.
    var deletedStatuses: [Status] {
        activityLog.lazy.filter { $0.marks.contains { $0.kind == .status && $0.isRemoved } }
            .flatMap(\.changes).compactMap { $0.after == nil ? $0.before?.status : nil }
    }

    /// The copy of a shared Status to add to the set of a Project; nil when the set has a Status like it, or the
    /// user deleted the copy (which only the Activity log tells).
    private func missingCopy(of original: Status, in projectID: Project.ID) -> Status? {
        guard original.projectID == nil else { return nil }
        let own = statuses(of: projectID)
        let copy = original.copied(to: projectID)
        if statuses[copy.id] != nil { return nil }
        if let similar = own.counterpart(of: original), similar.name.isSameName(as: original.name) { return nil }
        guard !deletedStatuses.contains(where: { $0.id == copy.id }) else { return nil }
        return Status(
            id: copy.id, name: Status.freeName(like: copy.name, besides: own.map(\.name)), position: copy.position,
            category: copy.category, projectID: projectID)
    }
}
