import Foundation

/// Undoes the change recorded in one Activity log entry by writing back the records
/// as they were before it. The undo is itself a change and gets its own Activity log entry.
///
/// Generic: it works for any command, because every entry carries the `before` and `after`
/// value of each record it changed. It refuses when a record has changed since (or was
/// already restored), so it never overwrites a later change.
/// What the migration of older data changed does not count (see `TrackerState.migrate`).
/// Task key counters are never rolled back: Task key numbers are never reused.
/// It also refuses when restoring would break a Tracker rule (see `TrackerState.ruleViolation`).
/// A Status that comes back gets a free name when another one of its set has its name by now.
///
/// Events live in the external calendar, which has no undo: their changes are undone by a compensating
/// change through the calendar boundary (delete a created Event, save the old details, re-create a deleted
/// Event, which then gets a new identifier). Where EventKit cannot restore the old state (changes to all
/// future occurrences of a recurring Event, a deleted occurrence) it throws `.cannotUndo`.
public struct UndoChange: Command {
    public static let name = "undo_change"
    public static let summary = """
        Undo the change of one Activity log entry by restoring the records as they were before it. \
        Fails if a record has changed since. The undo is itself logged; undoing it redoes the change.
        """
    public static let argumentDescriptions = ["entryID": "The id of the Activity log entry to undo."]

    /// The Activity log entry to undo.
    public var entryID: UUID

    public init(entryID: UUID) {
        self.entryID = entryID
    }

    public func execute(in context: inout CommandContext) async throws(CommandError) {
        guard let entry = context.state.activityLog.first(where: { $0.id == entryID }) else {
            throw .notFound("The Activity log entry")
        }
        guard entry.commandName != SprintRollover.name else {
            throw .cannotUndo("The end of a sprint cannot be undone. Move its Tasks to another sprint instead.")
        }
        let restorable = try Self.restorable(entry)
        // Compared with what the migration makes of the logged values: what it did since is not a later change.
        let expected = context.state.replacing(restorable, with: \.after).undoableRecords
            .mapValues(\.withoutRepositoryID)
        let current = context.state.undoableRecords.mapValues(\.withoutRepositoryID)
        for change in restorable {
            // A change always has a before or an after value.
            guard let id = (change.after ?? change.before)?.id else { continue }
            guard Self.isSame(current[id], expected[id]) else {
                throw .cannotUndo("This change can no longer be undone: \(id.readableKind) was changed afterwards.")
            }
        }
        if !entry.eventChanges.isEmpty {
            try await context.requireCalendarAccess()
            for change in entry.eventChanges { try await Self.checkUndoable(change, in: context) }
        }
        // Only a problem the undo itself introduces counts; one that sync brought in already does not.
        let earlier = context.state
        let earlierViolation = earlier.ruleViolation
        context.state = context.state.replacing(restorable, with: \.before, closingAt: context.now)
        context.state.giveFreeNamesToReturnedStatuses(since: earlier)
        // Checked before touching the calendar, which has no rollback.
        if let problem = context.state.ruleViolation, problem != earlierViolation {
            throw .cannotUndo("This change can no longer be undone: \(problem)")
        }
        if let problem = context.state.takenStatusNameProblem(since: earlier)
            ?? context.state.missingLabelProblem(since: earlier)
            ?? context.state.missingEpicProblem(since: earlier)
            ?? context.state.missingParentProblem(since: earlier)
            ?? context.state.sprintProblem(since: earlier, undoing: entry, at: context.now)
            ?? Self.lostTask(from: earlier, to: context.state, undoing: entry)
            ?? Self.leftInProject(from: earlier, to: context.state, undoing: entry) {
            throw .cannotUndo("This change can no longer be undone: \(problem)")
        }
        context.state.keepRepositoryIDs(of: earlier)
        context.state.keepUndoneLinksRemoved(since: earlier, at: context.now)
        for change in entry.eventChanges.reversed() { try await Self.compensate(change, in: &context) }
    }

    private static func isSame(_ current: TrackerRecord?, _ expected: TrackerRecord?) -> Bool {
        if let current, let expected { current.isSame(as: expected) } else { current == expected }
    }

    /// The changes that an undo takes back.
    private static func restorable(_ entry: ActivityEntry) throws(CommandError) -> [RecordChange] {
        let restorable = entry.changes.filter { change in
            // A link follows the pull request: only that it is there can be undone, not what GitHub says about it.
            if change.before?.gitHubLink != nil, change.after?.gitHubLink != nil { return false }
            // What was read of an issue stays read: it does not become a Task again, and a change does not come back.
            if change.after?.gitHubIssue != nil || change.onlyNotesRepositoryID { return false }
            return (change.after ?? change.before)?.id.kind != .taskKeyCounter
        }
        if restorable.isEmpty, entry.changes.contains(where: {
            $0.after?.gitHubLink != nil || $0.after?.gitHubIssue != nil || $0.onlyNotesRepositoryID
        }) {
            throw .cannotUndo("This only shows what happened on GitHub, so there is nothing to undo.")
        }
        return restorable
    }

    /// Why the undo would leave a Comment, a Relation or a link without its Task, or nil. Those sync brought without
    /// one do not count.
    private static func lostTask(
        from earlier: TrackerState, to state: TrackerState, undoing entry: ActivityEntry
    ) -> String? {
        lostTaskOfRelation(from: earlier, to: state, undoing: entry) ?? lostTaskOfComment(from: earlier, to: state)
            ?? lostTaskOfLink(from: earlier, to: state)
    }

    /// Why the undo would take a Project away from what was added to it since, or nil. Statuses that the app added by
    /// itself go with the Project. Tasks, Notes, labels, epics and sprints are in `TrackerState.ruleViolation`.
    private static func leftInProject(
        from earlier: TrackerState, to state: TrackerState, undoing entry: ActivityEntry
    ) -> String? {
        let removed = Set(earlier.projects.keys).subtracting(state.projects.keys)
        guard !removed.isEmpty else { return nil }
        let known = Set(entry.changes.compactMap { ($0.after ?? $0.before)?.id })
        let statuses = earlier.statuses.values.filter { status in
            status.projectID.map(removed.contains) ?? false && !status.isDefault
                && !known.contains(TrackerRecord.status(status).id)
        }
        if let name = statuses.map(\.name).min() {
            return "the Project has Statuses added since, such as “\(name)”."
        }
        if let name = state.repositories.values.filter({ removed.contains($0.projectID) }).map(\.repository).min() {
            return "the Project is connected to the repository \(name)."
        }
        return state.statusRules.values.filter { removed.contains($0.projectID) }.map(\.readableName).min()
            .map { "the Project has \($0)." }
    }

    private static func lostTaskOfLink(from earlier: TrackerState, to state: TrackerState) -> String? {
        let orphaned = state.orphanedLinks.subtracting(earlier.orphanedLinks).compactMap { state.gitHubLinks[$0] }
        guard let link = orphaned.min(by: { $0.name < $1.name }) else { return nil }
        return earlier.gitHubLinks[link.id] == nil
            ? "the Task of \(link.name) was deleted permanently."
            : "the Task has links, such as \(link.name)."
    }

    private static func lostTaskOfRelation(
        from earlier: TrackerState, to state: TrackerState, undoing entry: ActivityEntry
    ) -> String? {
        let orphaned = state.orphanedRelations.subtracting(earlier.orphanedRelations)
        let texts = orphaned.compactMap { id -> (text: String, isBack: Bool)? in
            guard let relation = state.relations[id] else { return nil }
            let text = relation.text { earlier.tasks[$0]?.key ?? entry.key(of: $0) }
            return (text, earlier.relations[id] == nil)
        }
        guard let (text, isBack) = texts.min(by: { $0.text < $1.text }) else { return nil }
        return isBack
            ? "a Task of the Relation “\(text)” was deleted permanently."
            : "the Task has Relations, such as “\(text)”."
    }

    private static func lostTaskOfComment(from earlier: TrackerState, to state: TrackerState) -> String? {
        let orphaned = state.orphanedComments.subtracting(earlier.orphanedComments)
        guard let comment = orphaned.compactMap({ state.comments[$0] }).min(by: { $0.createdAt < $1.createdAt })
        else { return nil }
        return earlier.comments[comment.id] == nil
            ? "the Task of Comment “\(comment.excerpt)” was deleted permanently."
            : "the Task has Comments, such as “\(comment.excerpt)”."
    }

    /// Writes the Event back as it was before the change.
    private static func compensate(_ change: EventChange, in context: inout CommandContext) async throws(CommandError) {
        switch (change.before, change.after) {
        case (nil, let after?):
            try await context.deleteEvent(after.ref, span: after.isRecurring ? .futureOccurrences : .thisOccurrence)
        case (let before?, let after?):
            _ = try await context.saveEvent(before.details, to: after.ref, span: .thisOccurrence)
        case (let before?, nil):
            _ = try await context.saveEvent(before.details, to: nil)
        case (nil, nil):
            break
        }
    }

    /// Throws `.cannotUndo` unless the calendar still holds the Event as the change left it and EventKit
    /// can restore the old state.
    private static func checkUndoable(_ change: EventChange, in context: CommandContext) async throws(CommandError) {
        if change.before != nil && change.span == .futureOccurrences {
            throw .cannotUndo(
                "Changes to all future occurrences of a recurring Event cannot be undone. Change the Event instead."
            )
        }
        guard let after = change.after else {
            if change.before?.isRecurring == true {
                throw .cannotUndo("A deleted occurrence of a recurring Event cannot be restored.")
            }
            return
        }
        let current: Event?
        do {
            current = try await context.calendar.event(after.ref)
        } catch {
            throw .calendarFailed(error.localizedDescription)
        }
        guard current == after else {
            throw .cannotUndo("This change can no longer be undone: the Event was changed afterwards.")
        }
    }
}

extension TrackerRecordID {
    /// The record's kind as a user reads it, e.g. "the Task".
    var readableKind: String {
        switch kind {
        case .status: "the Status"
        case .task: "the Task"
        case .project: "the Project"
        case .note: "the Note"
        case .label: "the label"
        case .epic: "the epic"
        case .milestone: "the milestone"
        case .sprintPlan: "the sprint settings"
        case .sprintResult: "the sprint"
        case .comment: "the Comment"
        case .relation: "the Relation"
        case .gitHubLink, .gitHubLinkRemoval, .gitHubIssue: "the GitHub link"
        case .repository: "the connected repository"
        case .statusRule: "the Status rule"
        case .taskKeyCounter: "the Task key counter"
        case .activityEntry: "the Activity log entry"
        case .capture: "the Capture"
        case .connectedAgent: "the Agent"
        case .savedView: "the Saved view"
        case .taskDraft: "the draft"
        }
    }
}
