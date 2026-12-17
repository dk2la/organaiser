import Foundation

/// Undoes the change recorded in one Activity log entry by writing back the records
/// as they were before it. The undo is itself a change and gets its own Activity log entry.
///
/// Generic: it works for any command, because every entry carries the `before` and `after`
/// value of each record it changed. It refuses when a record has changed since (or was
/// already restored), so it never overwrites a later change.
/// Task key counters are never rolled back: Task key numbers are never reused.
/// It also refuses when restoring would break a Tracker rule (see `TrackerState.ruleViolation`).
public struct UndoChange: Command {
    public static let name = "undo_change"

    /// The Activity log entry to undo.
    public var entryID: UUID

    public init(entryID: UUID) {
        self.entryID = entryID
    }

    public func execute(in context: inout CommandContext) throws(CommandError) {
        guard let entry = context.state.activityLog.first(where: { $0.id == entryID }) else {
            throw .notFound("The Activity log entry")
        }
        let restorable = entry.changes.filter { change in
            (change.after ?? change.before)?.id.kind != .taskKeyCounter
        }
        let current = context.state.undoableRecords
        for change in restorable {
            // A change always has a before or an after value.
            guard let id = (change.after ?? change.before)?.id else { continue }
            guard current[id] == change.after else {
                throw .cannotUndo("This change can no longer be undone: \(id.readableKind) was changed afterwards.")
            }
        }
        // Only a problem the undo itself introduces counts; one that sync brought in already does not.
        let earlierViolation = context.state.ruleViolation
        for change in restorable {
            guard let id = (change.after ?? change.before)?.id else { continue }
            context.state.setRecord(change.before, for: id)
        }
        if let problem = context.state.ruleViolation, problem != earlierViolation {
            throw .cannotUndo("This change can no longer be undone: \(problem)")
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
        case .taskKeyCounter: "the Task key counter"
        case .activityEntry: "the Activity log entry"
        }
    }
}
