import Foundation

/// When Tasks were completed or canceled follows their Status: a Task in an open category has neither time, one in a
/// Completed or Canceled category has the matching one.
///
/// Commands keep to that (`Task.enter`), but stored data may not: one device changed the category of a Status while
/// another one, offline, moved a Task into it, or an earlier version undid a change of the category. So the times are
/// corrected whenever data is loaded, merged or restored by an undo. In loaded and merged data that is not saved: a
/// device that was offline would otherwise overwrite newer changes to the Tasks. It follows from the records alone, so
/// every device that has the same ones shows the same times, and the next change of the Task saves them.
extension TrackerState {
    /// The times a stored Task has, while others are shown.
    struct StoredClosingTimes: Hashable, Sendable {
        let doneAt: Date?
        let canceledAt: Date?
    }

    /// Goes back to the stored times: records that arrive now can lead to others.
    mutating func restoreStoredClosingTimes() {
        for (id, stored) in storedClosingTimes {
            tasks[id]?.doneAt = stored.doneAt
            tasks[id]?.canceledAt = stored.canceledAt
        }
        storedClosingTimes = [:]
    }

    /// Corrects the times of Tasks that do not fit their Status. A Task that lacks its time was closed at `time`, or,
    /// when that is nil, when the Activity log says that it got into the Status or the Status into its category,
    /// whichever was later.
    mutating func correctClosingTimes(closingAt time: Date? = nil) {
        let wrong = tasks.values.filter { task in
            guard let category = statuses[task.statusID]?.category else { return false }
            return (task.doneAt != nil) != (category == .completed)
                || (task.canceledAt != nil) != (category == .canceled)
        }
        guard !wrong.isEmpty else { return }
        let changes = StatusChangeTimes(
            of: Set(wrong.map(\.id)), in: Set(wrong.map(\.statusID)), from: time == nil ? activityLog : [])
        for var task in wrong {
            guard let status = statuses[task.statusID] else { continue }
            let stored = StoredClosingTimes(doneAt: task.doneAt, canceledAt: task.canceledAt)
            let logged = [changes.moved[task.id], changes.recategorized[status.id]].compactMap(\.self).max()
            task.enter(status, at: time ?? logged ?? task.closedAt ?? task.createdAt)
            tasks[task.id] = task
            storedClosingTimes[task.id] = stored
        }
    }
}

/// When each of the Tasks last got another Status, and each of the Statuses another category.
private struct StatusChangeTimes {
    var moved: [Task.ID: Date] = [:]
    var recategorized: [Status.ID: Date] = [:]

    init(of tasks: Set<Task.ID>, in statuses: Set<Status.ID>, from log: [ActivityEntry]) {
        let matters = { (mark: ChangeMark) in
            switch mark.kind {
            case .task: mark.id.map(tasks.contains) ?? false
            case .status: mark.id.map(statuses.contains) ?? false
            default: false
            }
        }
        for entry in log where entry.marks.contains(where: matters) {  // Oldest first.
            for change in entry.changes {
                if let task = change.after?.task, task.statusID != change.before?.task?.statusID {
                    moved[task.id] = entry.time
                } else if let status = change.after?.status, status.category != change.before?.status?.category {
                    recategorized[status.id] = entry.time
                }
            }
        }
    }
}
