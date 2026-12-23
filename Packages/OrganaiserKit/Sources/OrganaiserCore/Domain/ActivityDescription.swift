import Foundation

extension ActivityEntry {
    /// A readable one-line description of the change, e.g. `Created Task T-1 “Buy milk”`.
    /// Built from the record changes, so every command gets one without extra code.
    public var summary: String {
        let parts = promotedChecklistItemSummary ?? movedChecklistItemSummary
            ?? movedStatusSummary + recordSummaries
            + shownEventChanges.compactMap(\.summary)
        let shown = parts.prefix(3)
        var text = shown.joined(separator: ", ")
        if parts.count > shown.count { text += " and \(parts.count - shown.count) more" }
        if text.isEmpty, changes.contains(where: \.isStatusChange) { text = "Reordered Statuses" }
        if text.isEmpty, let decision = captureDecisionSummary { text = decision }
        if text.isEmpty { text = commandName.replacingOccurrences(of: "_", with: " ").capitalizedFirstLetter }
        return isUndo ? "Undo: " + text.lowercasedFirstLetter : text
    }

    var isUndo: Bool { [UndoChange.name, UndoLastChange.name].contains(commandName) }
}

extension ActivityEntry {
    private var recordSummaries: [String] {
        let along = subtasksAlong
        let told = along.values.reduce(into: Set<Task.ID>()) { $0.formUnion($1) }
        return shownChanges.compactMap { change in
            let task = (change.after ?? change.before)?.task?.id
            if let task, told.contains(task) { return nil }
            guard let text = summary(of: change) else { return nil }
            guard let count = task.flatMap({ along[$0]?.count }) else { return text }
            return "\(text) with \(count) subtask\(count == 1 ? "" : "s")"
        }
    }

    /// The change in words, with the Task that the record belongs to.
    private func summary(of change: RecordChange) -> String? {
        if let text = relationSummary(of: change) ?? parentSummary(of: change) { return text }
        guard let text = change.summary, let taskID = (change.after ?? change.before)?.ownerTaskID else {
            return change.summary
        }
        let own = changes.lazy.compactMap { ($0.after ?? $0.before)?.task }.first { $0.id == taskID }?.key
        guard let key = own ?? relatedTasks?.first(where: { $0.id == taskID })?.key else { return text }
        return "\(text) on Task \(key)"
    }

    /// The record changes without what comes and goes with another record: the Statuses and labels of a Project,
    /// what belongs to a Task, the draft a Task was created from. Projects come first, so deleting a Project reads
    /// "Moved Project … to Trash, …".
    private var shownChanges: [RecordChange] {
        let addedOrRemoved = Set(changes.filter { $0.before == nil || $0.after == nil }.compactMap { change in
            (change.after ?? change.before)?.project?.id
        })
        let tasksAddedOrRemoved = Set(changes.filter { $0.before == nil || $0.after == nil }.compactMap { change in
            (change.after ?? change.before)?.task?.id
        })
        let shown = changes.filter { change in
            let record = change.after ?? change.before
            if let taskIDs = record?.taskIDs, !taskIDs.isEmpty { return tasksAddedOrRemoved.isDisjoint(with: taskIDs) }
            if isToldByDuplicate(change) { return false }
            // A draft goes when its Task is created, and comes back when that is undone.
            if record?.taskDraft != nil { return tasksAddedOrRemoved.isEmpty }
            guard let projectID = record?.status?.projectID ?? record?.label?.projectID else { return true }
            return !addedOrRemoved.contains(projectID)
        }
        return shown.enumerated().sorted { lhs, rhs in
            let isProject = { (change: RecordChange) in (change.after ?? change.before)?.id.kind == .project }
            return (isProject(lhs.element) ? 0 : 1, lhs.offset) < (isProject(rhs.element) ? 0 : 1, rhs.offset)
        }.map(\.element)
    }

    /// The Event changes worth naming: an Event created or removed together with its Task's link (scheduling
    /// a Task, or undoing that) is already told by `Scheduled Task …`.
    private var shownEventChanges: [EventChange] {
        let relinkedTasks = Set(changes.compactMap { change -> Task.ID? in
            guard case .task(let before)? = change.before, case .task(let after)? = change.after,
                  before.relinkedOnly(to: after) else { return nil }
            return after.id
        })
        return eventChanges.filter { change in
            guard let taskID = (change.after ?? change.before)?.linkedTaskID else { return true }
            return !relinkedTasks.contains(taskID)
        }
    }

    /// `Moved Status “…”` for a `move_status` entry: the Status it moved, taken from its arguments.
    private var movedStatusSummary: [String] {
        guard commandName == MoveStatus.name,
              let command = try? JSONDecoder().decode(MoveStatus.self, from: Data(arguments.utf8)),
              let status = changes.lazy.compactMap({ $0.after }).compactMap({ record -> Status? in
                  if case .status(let status) = record, status.id == command.statusID { return status }
                  return nil
              }).first
        else { return [] }
        return ["Moved \(TrackerRecord.status(status).readableName ?? "Status")"]
    }
}

extension ActivityEntry {
    /// What a Capture step changed when it created nothing, e.g. `Discarded a Proposal of Capture “…”`.
    private var captureDecisionSummary: String? {
        guard let name = changes.lazy.compactMap({ ($0.after ?? $0.before)?.capture?.readableName }).first
        else { return nil }
        switch commandName {
        case DiscardProposal.name: return "Discarded a Proposal of \(name)"
        case EditProposal.name, ChangeProposalType.name: return "Edited a Proposal of \(name)"
        case ConfirmProposal.name: return "Confirmed a Proposal of \(name)"
        case RetryCapture.name: return "Retried \(name)"
        default: return "Changed \(name)"
        }
    }
}

extension ActivityEntry {
    /// `Promoted Checklist item “…” of Task T-1 to Task T-2` for a `promote_checklist_item` entry.
    private var promotedChecklistItemSummary: [String]? {
        guard commandName == PromoteChecklistItem.name,
              let command = try? JSONDecoder().decode(PromoteChecklistItem.self, from: Data(arguments.utf8))
        else { return nil }
        var parent: Task?
        var promoted: Task?
        for change in changes {
            switch (change.before, change.after) {
            case (nil, .task(let task)?): promoted = task
            case (.task(let task)?, .task?): parent = task
            default: break
            }
        }
        guard let parent, let promoted,
              let item = parent.checklistItems.first(where: { $0.id == command.item })
        else { return nil }
        return ["Promoted Checklist item “\(item.title)” of Task \(parent.key) to Task \(promoted.key)"]
    }
}

extension ActivityEntry {
    /// `Moved Checklist item “…” in Task T-1` for a `move_checklist_item` entry, naming the item the
    /// command moved (when two neighbours swap places, the changes alone do not say which one moved).
    private var movedChecklistItemSummary: [String]? {
        guard commandName == MoveChecklistItem.name,
              let command = try? JSONDecoder().decode(MoveChecklistItem.self, from: Data(arguments.utf8)),
              case .task(let task)? = changes.first?.after,
              let item = task.checklistItems.first(where: { $0.id == command.item })
        else { return nil }
        return ["Moved \(item.readableName) in Task \(task.key)"]
    }
}

extension RecordChange {
    var isStatusChange: Bool { (after ?? before)?.id.kind == .status }

    /// Whether the record went to Trash or came back, and nothing else changed.
    var isOnlyTrashChange: Bool {
        guard let before, let after else { return false }
        return before.isInTrash != after.isInTrash && before.withoutTrashFields == after.withoutTrashFields
    }

    /// `Created …`, `Moved …`, `Changed …` or `Removed …` plus the record; nil for bookkeeping records
    /// and for Statuses that only changed place because another Status was added, moved or deleted.
    var summary: String? {
        switch (before, after) {
        case (nil, let after?): after.readableName.map { "Created \($0)" }
        case (_?, let after?) where isOnlyTrashChange:
            after.readableName.map { after.isInTrash ? "Moved \($0) to Trash" : "Restored \($0) from Trash" }
        case (let before?, nil) where before.isInTrash:
            before.readableName.map { "Deleted \($0) permanently" }
        case (.status(let before)?, .status(let after)?) where before.repositionedOnly(to: after): nil
        case (.status(let before)?, .status(let after)?) where before.recategorizedOnly(to: after):
            "Changed the category of Status “\(after.name)” to \(after.category.name)"
        // The Task was completed, canceled or reopened because its Status changed category.
        case (.task(let before)?, .task(let after)?) where before.closedOrReopenedOnly(to: after): nil
        // What a Capture step did is told by the items it created, or by `captureDecisionSummary`.
        case (.capture?, .capture?): nil
        case (.task(let before)?, .task(let after)?) where before.reorderedOnly(to: after):
            TrackerRecord.task(after).readableName.map { "Reordered \($0)" }
        case (.task(let before)?, .task(let after)?) where before.movedOnly(to: after):
            TrackerRecord.task(after).readableName.map { "Moved \($0)" }
        case (.task(let before)?, .task(let after)?) where before.relabeledOnly(to: after):
            TrackerRecord.task(after).readableName.map { "Changed the labels of \($0)" }
        case (.task(let before)?, .task(let after)?) where before.key != after.key:
            before.rekeyedSummary(to: after)
        case (.project(let before)?, .project(let after)?) where before.key != after.key:
            "Changed the key of Project \(before.key) “\(after.name)” to \(after.key)"
        case (.project(let before)?, .project(let after)?) where before.withSettings(of: after) == after
            && before != after:
            "Changed the settings of Project \(after.key) “\(after.name)”"
        case (.task(let before)?, .task(let after)?) where before.checklistChangeSummary(to: after) != nil:
            before.checklistChangeSummary(to: after)
        case (.task(let before)?, .task(let after)?) where before.relinkedOnly(to: after):
            TrackerRecord.task(after).readableName.map { name in
                (after.eventLinks?.count ?? 0) > (before.eventLinks?.count ?? 0)
                    ? "Scheduled \(name)" : "Unscheduled \(name)"
            }
        case (.savedView(let before)?, .savedView(let after)?): before.changeSummary(to: after)
        case (_?, let after?): after.readableName.map { "Changed \($0)" }
        case (let before?, nil): before.readableName.map { "Removed \($0)" }
        case (nil, nil): nil
        }
    }
}

extension EventChange {
    /// `Created …`, `Moved …`, `Changed …` or `Removed …` plus the Event's title, and for an occurrence of a
    /// recurring Event which occurrences changed.
    var summary: String? {
        guard let text = action else { return nil }
        guard before?.isRecurring == true else { return text }
        switch span {
        case .thisOccurrence: return text + " (this occurrence)"
        case .futureOccurrences: return text + " (this and future occurrences)"
        }
    }

    private var action: String? {
        switch (before, after) {
        case (nil, let after?): "Created \(after.readableName)"
        case (let before?, let after?):
            before.details.withTimes(of: after) == after.details
                ? "Moved \(after.readableName)" : "Changed \(after.readableName)"
        case (let before?, nil): "Removed \(before.readableName)"
        case (nil, nil): nil
        }
    }
}

extension Event {
    var readableName: String { "Event “\(title)”" }
}

private extension Task {
    /// Whether `other` is this Task with other labels and nothing else changed.
    func relabeledOnly(to other: Task) -> Bool {
        var relabeled = self
        relabeled.labelIDs = other.labelIDs
        return labelIDs != other.labelIDs && relabeled == other
    }

    /// Whether `other` is this Task with other Event links (scheduled or unscheduled) and nothing else changed.
    func relinkedOnly(to other: Task) -> Bool {
        var relinked = self
        relinked.eventLinks = other.eventLinks
        return eventLinks != other.eventLinks && relinked == other
    }

    /// Whether `other` is this Task in the same Status with only its completion or cancel time changed.
    func closedOrReopenedOnly(to other: Task) -> Bool {
        var changed = self
        changed.doneAt = other.doneAt
        changed.canceledAt = other.canceledAt
        return self != other && changed == other
    }
}

extension Task {
    /// Whether `other` is this Task in another Status, and so maybe at another place in the Manual order, and
    /// nothing else changed.
    func movedOnly(to other: Task) -> Bool {
        var moved = self
        moved.statusID = other.statusID
        moved.doneAt = other.doneAt
        moved.canceledAt = other.canceledAt
        moved.manualOrder = other.manualOrder
        return statusID != other.statusID && moved == other
    }

    /// How the checklist changed when `other` is this Task with only one checklist change, e.g.
    /// `Ticked Checklist item “A” of Task T-1`; nil when anything else changed.
    fileprivate func checklistChangeSummary(to other: Task) -> String? {
        var unchanged = self
        unchanged.checklist = other.checklist
        guard unchanged == other else { return nil }
        return checklistChange(to: other).map { "\($0.text) \($0.link) Task \(other.key)" }
    }

    /// The one change that makes the checklist that of `other`, e.g. "Ticked Checklist item “A”", with the word
    /// that links it to the Task; nil when there are several.
    func checklistChange(to other: Task) -> (text: String, link: String)? {
        let old = checklistItems
        let new = other.checklistItems
        let oldIDs = Set(old.map(\.id))
        let newIDs = Set(new.map(\.id))
        if new.count == old.count + 1, oldIDs.isSubset(of: newIDs),
           let added = new.first(where: { !oldIDs.contains($0.id) }) {
            return ("Added \(added.readableName)", "to")
        }
        if old.count == new.count + 1, newIDs.isSubset(of: oldIDs),
           let removed = old.first(where: { !newIDs.contains($0.id) }) {
            return ("Removed \(removed.readableName)", "from")
        }
        guard oldIDs == newIDs, old.count == new.count else { return nil }
        guard old.map(\.id) == new.map(\.id) else {
            // The moved item: without it, both orders are the same. (For two neighbours that swapped
            // places either one fits; the upper one is named.)
            let moved = new.first { item in
                old.map(\.id).filter { $0 != item.id } == new.map(\.id).filter { $0 != item.id }
            }
            return moved.map { ("Moved \($0.readableName)", "in") }
        }
        let changed = zip(old, new).filter { $0 != $1 }
        guard changed.count == 1, let (before, after) = changed.first else { return nil }
        if before.title != after.title { return ("Changed \(after.readableName)", "of") }
        return ("\(after.isDone ? "Ticked" : "Unticked") \(before.readableName)", "of")
    }

    /// `Moved Task ORG-3 “…” to Project WORK as WORK-1`, or `Changed the key of Task ORG-3 “…” to OGR-3`.
    fileprivate func rekeyedSummary(to other: Task) -> String {
        let name = "Task \(key) “\(other.title)”"
        if projectID == other.projectID { return "Changed the key of \(name) to \(other.key)" }
        if other.projectID == nil { return "Moved \(name) out of its Project as \(other.key)" }
        return "Moved \(name) to Project \(other.key.prefix) as \(other.key)"
    }
}

private extension Project {
    func withSettings(of other: Project) -> Project {
        var result = self
        result.closesParents = other.closesParents
        result.closesSubtasks = other.closesSubtasks
        return result
    }
}

private extension ChecklistItem {
    var readableName: String { "Checklist item “\(title)”" }
}

private extension Status {
    /// Whether `other` is this Status at another place on the board and nothing else changed.
    func repositionedOnly(to other: Status) -> Bool {
        var moved = self
        moved.position = other.position
        return position != other.position && moved == other
    }

    /// Whether `other` is this Status in another category (and at its place there) and nothing else changed.
    func recategorizedOnly(to other: Status) -> Bool {
        var moved = self
        moved.category = other.category
        moved.position = other.position
        return category != other.category && moved == other
    }
}

private extension EventDetails {
    func withTimes(of event: Event) -> EventDetails {
        var result = self
        result.start = event.start
        result.end = event.end
        return result
    }
}

extension TrackerRecord {
    /// How the record is named in the Activity log; nil for records the user never sees.
    var readableName: String? {
        switch self {
        case .status(let status): "Status “\(status.name)”"
        case .task(let task): "Task \(task.key) “\(task.title)”"
        case .project(let project): "Project \(project.key) “\(project.name)”"
        case .note(let note): "Note “\(note.title)”"
        case .label(let label): "Label “\(label.name)”"
        case .capture(let capture): capture.readableName
        case .comment(let comment): "Comment “\(comment.excerpt)”"
        case .savedView(let view): "Saved view “\(view.name)”"
        case .taskDraft(let draft): "draft “\(draft.name)”"
        case .taskKeyCounter, .activityEntry, .connectedAgent, .relation: nil
        }
    }
}

private extension TrackerRecord {
    /// Whether the record is a Task, Note or Project in Trash.
    var isInTrash: Bool {
        switch self {
        case .task(let task): task.isInTrash
        case .note(let note): note.isInTrash
        case .project(let project): project.isInTrash
        case .status, .label, .taskKeyCounter, .activityEntry, .capture, .comment, .relation, .connectedAgent,
             .savedView, .taskDraft: false
        }
    }

    /// The record with its Trash fields cleared, to tell a move to or from Trash from other changes.
    var withoutTrashFields: TrackerRecord {
        switch self {
        case .task(var task):
            task.deletedAt = nil
            task.deletedWithProject = nil
            task.deletedWithTask = nil
            return .task(task)
        case .note(var note):
            note.deletedAt = nil
            note.deletedWithProject = nil
            return .note(note)
        case .project(var project):
            project.deletedAt = nil
            return .project(project)
        case .status, .label, .taskKeyCounter, .activityEntry, .capture, .comment, .relation, .connectedAgent,
             .savedView, .taskDraft:
            return self
        }
    }
}

extension String {
    var capitalizedFirstLetter: String { prefix(1).uppercased() + dropFirst() }
    var lowercasedFirstLetter: String { prefix(1).lowercased() + dropFirst() }
}
