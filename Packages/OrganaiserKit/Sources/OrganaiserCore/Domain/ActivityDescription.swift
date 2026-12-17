extension ActivityEntry {
    /// A readable one-line description of the change, e.g. `Created Task T-1 “Buy milk”`.
    /// Built from the record changes, so every command gets one without extra code.
    public var summary: String {
        let parts = changes.compactMap(\.summary) + eventChanges.compactMap(\.summary)
        let shown = parts.prefix(3)
        var text = shown.joined(separator: ", ")
        if parts.count > shown.count { text += " and \(parts.count - shown.count) more" }
        if text.isEmpty { text = commandName.replacingOccurrences(of: "_", with: " ").capitalizedFirstLetter }
        guard commandName == UndoChange.name else { return text }
        return "Undo: " + text.lowercasedFirstLetter
    }
}

extension RecordChange {
    /// `Created …`, `Moved …`, `Changed …` or `Removed …` plus the record; nil for bookkeeping records.
    var summary: String? {
        switch (before, after) {
        case (nil, let after?): after.readableName.map { "Created \($0)" }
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
    /// `Created …`, `Moved …`, `Changed …` or `Removed …` plus the Event's title.
    var summary: String? {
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
        case .taskKeyCounter, .activityEntry: nil
        }
    }
}

private extension String {
    var capitalizedFirstLetter: String { prefix(1).uppercased() + dropFirst() }
    var lowercasedFirstLetter: String { prefix(1).lowercased() + dropFirst() }
}
