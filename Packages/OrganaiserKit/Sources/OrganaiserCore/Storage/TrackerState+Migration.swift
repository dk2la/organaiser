import Foundation

extension TrackerState {
    /// Brings data that an earlier version wrote, or that is not complete, to what this version expects.
    ///
    /// It runs whenever data is loaded or merged, whatever store it comes from, and is setup, not a change by
    /// an Actor: it has no Activity log entry. Returns what has to be saved.
    ///
    /// `UndoChange` runs it too, to tell what an Actor changed from what the migration changed. That works for
    /// every step that follows these rules:
    /// - deterministic: the result depends only on the records, so two devices end up with the same ones
    ///   (derive the ids of new records from existing ids);
    /// - repeatable: on migrated data it changes nothing.
    ///
    /// The steps for the Statuses of Projects and the Notes of Captures change only this data and save nothing (see
    /// `TrackerState+StatusSets` and `TrackerState+CaptureNotes`).
    ///
    /// The completion and cancellation times of Tasks are corrected last, after the repairs of a merge
    /// (`correctClosingTimes`).
    ///
    /// Steps run in order; add a new one here. A value that follows from one record alone is better derived
    /// while decoding it, as `Status.category` is: then nothing has to be saved or synced.
    mutating func migrate() -> [TrackerChange] {
        let changes = addMissingStatuses()
        completeStatusesOfProjects()
        moveTasksToStatusesOfTheirProject()
        makeNotesOfCaptures()
        return changes + addMissingDuplicates()
    }

    /// This data with the records of `changes` as they were before or after them, migrated like loaded data:
    /// an Activity log entry may hold values an earlier version wrote.
    /// `time` is when Tasks are closed that this puts into a closed category (see `correctClosingTimes`).
    func replacing(
        _ changes: [RecordChange], with side: KeyPath<RecordChange, TrackerRecord?>, closingAt time: Date? = nil
    ) -> TrackerState {
        var result = self
        for change in changes {
            // A change always has a before or an after value.
            guard let id = (change.after ?? change.before)?.id else { continue }
            result.setRecord(change[keyPath: side], for: id)
            // The Statuses of a Project go with it: the entry may be older than they are.
            if change[keyPath: side] == nil, let project = (change.after ?? change.before)?.project {
                result.statuses = result.statuses.filter { $0.value.projectID != project.id }
            }
        }
        _ = result.migrate()
        result.correctClosingTimes(closingAt: time)
        return result
    }

    /// Every category of the set for Tasks without a Project has at least one Status: one without any gets its default
    /// Status. So a new organizer (or one whose data sync removed, e.g. after signing out of iCloud) starts with
    /// `Status.defaults`.
    /// The added records are provisional: the user may have changed or replaced them on another device.
    private mutating func addMissingStatuses() -> [TrackerChange] {
        let present = Set(statuses(of: nil).map(\.category))
        return StatusCategory.allCases.filter { !present.contains($0) }.map { category in
            let status = Status.defaultStatus(in: category, of: nil, besides: statuses)
            statuses[status.id] = status
            return .saveProvisional(.status(status))
        }
    }
}
