import Foundation

extension ActivityEntry {
    /// A readable one-line description of the change, e.g. `Created Task T-1 “Buy milk”`.
    /// Built from the record changes, so every command gets one without extra code.
    public var summary: String {
        let parts = movedStatusSummary + changes.compactMap(\.summary) + eventChanges.compactMap(\.summary)
        let shown = parts.prefix(3)
        var text = shown.joined(separator: ", ")
        if parts.count > shown.count { text += " and \(parts.count - shown.count) more" }
        if text.isEmpty, changes.contains(where: \.isStatusChange) { text = "Reordered Statuses" }
        if text.isEmpty { text = commandName.replacingOccurrences(of: "_", with: " ").capitalizedFirstLetter }
        guard commandName == UndoChange.name else { return text }
        return "Undo: " + text.lowercasedFirstLetter
    }
}

extension ActivityEntry {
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

extension RecordChange {
    var isStatusChange: Bool { (after ?? before)?.id.kind == .status }

    /// `Created …`, `Moved …`, `Changed …` or `Removed …` plus the record; nil for bookkeeping records
    /// and for Statuses that only changed place because another Status was added, moved or deleted.
    var summary: String? {
        switch (before, after) {
        case (nil, let after?): after.readableName.map { "Created \($0)" }
        case (.status(let before)?, .status(let after)?) where before.repositionedOnly(to: after): nil
        case (.task(let before)?, .task(let after)?) where before.movedOnly(to: after):
            TrackerRecord.task(after).readableName.map { "Moved \($0)" }
        case (.task(let before)?, .task(let after)?) where before.key != after.key:
            before.rekeyedSummary(to: after)
        case (.project(let before)?, .project(let after)?) where before.key != after.key:
            "Changed the key of Project \(before.key) “\(after.name)” to \(after.key)"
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
    /// Whether `other` is this Task in another Status and nothing else changed.
    func movedOnly(to other: Task) -> Bool {
        var moved = self
        moved.statusID = other.statusID
        moved.doneAt = other.doneAt
        return statusID != other.statusID && moved == other
    }
}

private extension Task {
    /// `Moved Task ORG-3 “…” to Project WORK as WORK-1`, or `Changed the key of Task ORG-3 “…” to OGR-3`.
    func rekeyedSummary(to other: Task) -> String {
        let name = "Task \(key) “\(other.title)”"
        if projectID == other.projectID { return "Changed the key of \(name) to \(other.key)" }
        if other.projectID == nil { return "Moved \(name) out of its Project as \(other.key)" }
        return "Moved \(name) to Project \(other.key.prefix) as \(other.key)"
    }
}

private extension Status {
    /// Whether `other` is this Status at another place on the board and nothing else changed.
    func repositionedOnly(to other: Status) -> Bool {
        var moved = self
        moved.position = other.position
        return position != other.position && moved == other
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
        case .taskKeyCounter, .activityEntry: nil
        }
    }
}

private extension String {
    var capitalizedFirstLetter: String { prefix(1).uppercased() + dropFirst() }
    var lowercasedFirstLetter: String { prefix(1).lowercased() + dropFirst() }
}
