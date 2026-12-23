import Foundation

/// Puts a change to a Task into words for its timeline, where the Task itself need not be named.
///
/// A new Task property needs a part here and a line in `withToldFields`; until then a change to it reads
/// "Changed the Task".
struct TaskChangeWords {
    let namesBefore: RecordNames
    let namesAfter: RecordNames
    let isUndo: Bool
    /// The Task key of another Task at that time, if it is known.
    let key: (Task.ID) -> TaskKey?
    /// The name of the sprint the Task was in at that time.
    let sprint: (Task) -> String?
    /// The day of the change.
    let today: Day
    /// How the user writes dates.
    let locale: Locale

    /// What changed, each starting with a capital letter; empty when nothing did that is worth telling.
    func parts(from before: Task?, to after: Task?) -> [String] {
        guard let after else { return ["Deleted the Task permanently"] }
        guard let before else { return [isUndo ? "Brought back the Task" : "Created the Task"] }
        let parts = [
            trash(before, after), title(before, after), project(before, after), status(before, after),
            closing(before, after), description(before, after),
            value("priority", before.priority?.name, after.priority?.name),
            labels(before, after),
            value("Deadline", name(before.deadline), name(after.deadline)),
            value("Planned date", name(before.plannedDate), name(after.plannedDate)),
            value("epic", epic(before.epicID, \.epics, namesBefore, namesAfter),
                  epic(after.epicID, \.epics, namesAfter, namesBefore)),
            value("milestone", epic(before.milestoneID, \.milestones, namesBefore, namesAfter),
                  epic(after.milestoneID, \.milestones, namesAfter, namesBefore)),
            value("sprint", sprint(before), sprint(after)),
            estimate(before, after), value("Agent", before.agent, after.agent), parent(before, after),
            checklist(before, after), events(before, after)
        ].compactMap(\.self)
        return parts.isEmpty && Self.withToldFields(of: after, before) != after ? ["Changed the Task"] : parts
    }

    /// `task` with the values of `other` in the fields that are told, and in those that are not worth telling,
    /// such as the place in the Manual order.
    private static func withToldFields(of other: Task, _ task: Task) -> Task {
        var result = task
        result.deletedAt = other.deletedAt
        result.deletedWithProject = other.deletedWithProject
        result.deletedWithTask = other.deletedWithTask
        result.title = other.title
        result.projectID = other.projectID
        result.key = other.key
        result.aliases = other.aliases
        result.statusID = other.statusID
        result.doneAt = other.doneAt
        result.canceledAt = other.canceledAt
        result.description = other.description
        result.priority = other.priority
        result.labelIDs = other.labelIDs
        result.deadline = other.deadline
        result.plannedDate = other.plannedDate
        result.agent = other.agent
        result.epicID = other.epicID
        result.milestoneID = other.milestoneID
        result.estimate = other.estimate
        result.sprintID = other.sprintID
        result.parentID = other.parentID
        result.checklist = other.checklist
        result.eventLinks = other.eventLinks
        result.manualOrder = other.manualOrder
        return result
    }

    private func trash(_ before: Task, _ after: Task) -> String? {
        guard before.isInTrash != after.isInTrash else { return nil }
        guard after.isInTrash else { return "Restored from Trash" }
        if after.deletedWithTask != nil { return "Moved to Trash with its parent" }
        return after.deletedWithProject == true ? "Moved to Trash with its Project" : "Moved to Trash"
    }

    private func parent(_ before: Task, _ after: Task) -> String? {
        guard before.parentID != after.parentID else { return nil }
        let name = { (id: Task.ID) in key(id)?.description ?? "a deleted Task" }
        guard let new = after.parentID else { return before.parentID.map { "Detached from parent \(name($0))" } }
        return before.parentID.map { "Moved from parent \(name($0)) to \(name(new))" }
            ?? "Made a subtask of \(name(new))"
    }

    private func title(_ before: Task, _ after: Task) -> String? {
        before.title == after.title ? nil : "Renamed from “\(before.title)” to “\(after.title)”"
    }

    private func project(_ before: Task, _ after: Task) -> String? {
        if before.projectID == after.projectID {
            return before.key == after.key ? nil : "Changed the Task key from \(before.key) to \(after.key)"
        }
        guard let id = after.projectID else {
            return "Moved out of \(Self.project(before.projectID, namesBefore, namesAfter)) as \(after.key)"
        }
        return "Moved to \(Self.project(id, namesAfter, namesBefore)) as \(after.key)"
    }

    private static func project(_ id: Project.ID?, _ names: RecordNames, _ others: RecordNames) -> String {
        id.flatMap { names.projects[$0] ?? others.projects[$0] }.map { "Project “\($0)”" } ?? "a deleted Project"
    }

    private func status(_ before: Task, _ after: Task) -> String? {
        guard before.statusID != after.statusID else { return nil }
        let old = Self.status(before.statusID, namesBefore, namesAfter)
        let new = Self.status(after.statusID, namesAfter, namesBefore)
        // In another Project it is in the Status of the same name there.
        return old == new ? nil : "Moved from \(old) to \(new)"
    }

    private static func status(_ id: Status.ID, _ names: RecordNames, _ others: RecordNames) -> String {
        (names.statuses[id] ?? others.statuses[id]).map { "“\($0)”" } ?? "a deleted Status"
    }

    /// The Task stayed in its Status, and that one began or stopped to count as closed.
    private func closing(_ before: Task, _ after: Task) -> String? {
        guard before.statusID == after.statusID,
              (before.doneAt == nil) != (after.doneAt == nil) || (before.canceledAt == nil) != (after.canceledAt == nil)
        else { return nil }
        let what = after.doneAt != nil ? "Completed" : after.canceledAt != nil ? "Canceled" : "Reopened"
        return "\(what), because \(Self.status(after.statusID, namesAfter, namesBefore)) changed its category"
    }

    private func description(_ before: Task, _ after: Task) -> String? {
        switch (before.description, after.description) {
        case (nil, _?): "Added a description"
        case (_?, nil): "Removed the description"
        case (let old, let new): old == new ? nil : "Changed the description"
        }
    }

    private func value(_ property: String, _ before: String?, _ after: String?) -> String? {
        guard before != after else { return nil }
        guard let after else { return "Removed the \(property) (\(before ?? ""))" }
        guard let before else { return "Set the \(property) to \(after)" }
        return "Changed the \(property) from \(before) to \(after)"
    }

    /// Labels swapped for ones with the same name, as when the Task moves, are not worth telling.
    private func labels(_ before: Task, _ after: Task) -> String? {
        guard before.labelIDs != after.labelIDs else { return nil }
        let old = Self.labels(of: before, namesBefore, namesAfter)
        let new = Self.labels(of: after, namesAfter, namesBefore)
        let parts = [("added", new.subtracting(old)), ("removed", old.subtracting(new))].compactMap { verb, names in
            names.isEmpty ? nil : "\(verb) the label\(names.count == 1 ? "" : "s") "
                + names.sorted { $0.localizedLowercase < $1.localizedLowercase }.map { "“\($0)”" }
                .joined(separator: ", ")
        }
        guard !parts.isEmpty else { return nil }
        let text = parts.joined(separator: " and ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// The names of the labels that are known; one that has not arrived yet is told once it is here.
    private static func labels(of task: Task, _ names: RecordNames, _ others: RecordNames) -> Set<String> {
        Set((task.labelIDs ?? []).compactMap { names.label($0) ?? others.label($0) })
    }

    /// The name of the epic or milestone with this id, also when it was deleted in between.
    private func epic(
        _ id: UUID?, _ kind: KeyPath<RecordNames, [UUID: String]>, _ names: RecordNames, _ others: RecordNames
    ) -> String? {
        id.map { id in (names[keyPath: kind][id] ?? others[keyPath: kind][id]).map { "“\($0)”" } ?? "a deleted one" }
    }

    /// Points as the Project of the Task called them at the time. Without estimates there it is not told.
    private func estimate(_ before: Task, _ after: Task) -> String? {
        guard before.estimate != after.estimate else { return nil }
        let name = { (task: Task, names: RecordNames) -> String? in
            guard let points = task.estimate else { return nil }
            return task.projectID.flatMap { names.estimateSettings[$0]?.value(of: points).name }
        }
        return value("estimate", name(before, namesBefore), name(after, namesAfter))
    }

    private func name(_ day: Day?) -> String? { day?.name(today: today, in: locale) }

    private func checklist(_ before: Task, _ after: Task) -> String? {
        guard before.checklistItems != after.checklistItems else { return nil }
        return before.checklistChange(to: after)?.text ?? "Changed the Checklist"
    }

    private func events(_ before: Task, _ after: Task) -> String? {
        let old = before.eventLinks ?? [], new = after.eventLinks ?? []
        guard old != new else { return nil }
        return switch new.count - old.count {
        case 1...: "Scheduled as an Event"
        case ..<0: "Removed the link to an Event"
        default: "Changed the link to an Event"
        }
    }
}
