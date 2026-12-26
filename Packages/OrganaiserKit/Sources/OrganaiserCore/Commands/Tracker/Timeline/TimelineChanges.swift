import Foundation

extension TrackerState {
    /// Everything that happened to a Task, oldest first. Items of the same moment are ordered by id, so every
    /// device shows them alike.
    func timeline(of task: Task.ID, in timeZone: TimeZone, locale: Locale, now: Date) -> TaskTimeline {
        let changes = TimelineChanges(state: self, taskID: task, timeZone: timeZone, locale: locale, now: now)
            .items()
        let items = (comments(on: task).map(TimelineItem.init) + changes).sorted {
            ($0.time, $0.id.uuidString) < ($1.time, $1.id.uuidString)
        }
        return TaskTimeline(items: items, omitted: 0)
    }
}

/// The names of Statuses, Projects, labels, epics and milestones at one moment.
struct RecordNames {
    private(set) var statuses: [Status.ID: String]
    private(set) var projects: [Project.ID: String]
    private(set) var epics: [Epic.ID: String]
    private(set) var milestones: [Milestone.ID: String]
    /// How the Projects counted estimates; those without them are not here.
    private(set) var estimateSettings: [Project.ID: EstimateSettings]
    private var labels: [TaskLabel.ID: TaskLabel]

    init(_ state: TrackerState) {
        statuses = state.statuses.mapValues(\.name)
        projects = state.projects.mapValues(\.name)
        epics = state.epics.mapValues(\.name)
        milestones = state.milestones.mapValues(\.name)
        estimateSettings = state.projects.compactMapValues(\.estimateSettings)
        labels = state.labels
    }

    /// The name of the label, or of the one it was merged into.
    func label(_ id: TaskLabel.ID) -> String? { labels.resolved(id)?.name }

    /// Goes back to before `change`.
    mutating func rewind(_ change: RecordChange) {
        switch change.before {
        case .status(let status): statuses[status.id] = status.name
        case .project(let project):
            projects[project.id] = project.name
            estimateSettings[project.id] = project.estimateSettings
        case .epic(let epic): epics[epic.id] = epic.name
        case .milestone(let milestone): milestones[milestone.id] = milestone.name
        case .label(let label): labels[label.id] = label
        default: break
        }
    }
}

/// Finds the changes to one Task in the Activity log and puts them into words.
///
/// It goes through the log once, from the end: that way it knows what each Status, Project and label was called at the
/// time, also when it was renamed or deleted since.
struct TimelineChanges {
    let state: TrackerState
    let taskID: Task.ID
    let timeZone: TimeZone
    let locale: Locale
    let now: Date

    /// Latest first.
    func items() -> [TimelineItem] {
        var items: [TimelineItem] = []
        var names = RecordNames(state)
        let sprints = SprintIndex(state, now: now)
        for entry in state.activityLog.reversed() where matters(entry) {
            var earlier = names
            for change in entry.changes.reversed() { earlier.rewind(change) }
            if let text = text(of: entry, from: earlier, to: names, sprints: sprints) {
                items.append(TimelineItem(
                    id: entry.id, kind: .change, time: entry.time, actor: entry.actor, text: text))
            }
            names = earlier
        }
        return items
    }

    /// Whether the entry can tell something about the Task, or renamed something. Most entries do neither.
    private func matters(_ entry: ActivityEntry) -> Bool {
        entry.marks.contains { mark in
            switch mark.kind {
            case .task: mark.id == taskID || mark.facts.contains(.parent)
            case .status, .project, .epic, .milestone, .label: !mark.isAdded
            case .gitHubLink, .gitHubIssue, .comment, .relation, .sprintResult: true
            default: false
            }
        }
    }

    /// What the entry did to the Task, e.g. "Moved from “To Do” to “Done”, set the priority to High"; nil when
    /// there is nothing to tell.
    private func text(
        of entry: ActivityEntry, from before: RecordNames, to after: RecordNames, sprints: SprintIndex
    ) -> String? {
        var parts: [String] = []
        var gitHubParts: [String] = []
        for change in entry.changes {
            switch change.after ?? change.before {
            case .task(let task) where task.id == taskID:
                let words = TaskChangeWords(
                    namesBefore: before, namesAfter: after, isUndo: entry.isUndo,
                    key: { entry.key(of: $0) ?? state.tasks[$0]?.key },
                    sprint: { sprints.name(of: $0, at: entry.time) },
                    today: Day(containing: entry.time, in: timeZone), locale: locale)
                parts.insert(contentsOf: words.parts(from: change.before?.task, to: change.after?.task), at: 0)
            case .gitHubLink(let link) where link.taskID == taskID:
                if let part = change.gitHubWords { gitHubParts.append(part) }
            default:
                if let part = partBesideTask(for: change, in: entry) { parts.append(part) }
            }
        }
        // The ids of links say nothing to the reader: #9 comes before #12.
        parts += gitHubParts.sorted { $0.compare($1, options: .numeric) == .orderedAscending }
        parts += subtaskParts(of: entry)
        guard let first = parts.first else { return nil }
        let text = ([first] + parts.dropFirst().map(\.lowercasedFirstLetter)).joined(separator: ", ")
        return entry.isUndo ? "Undo: " + text.lowercasedFirstLetter : text
    }

    /// What a record that belongs to the Task tells about it.
    private func partBesideTask(for change: RecordChange, in entry: ActivityEntry) -> String? {
        switch change.after ?? change.before {
        case .comment(let comment) where comment.taskID == taskID: Self.part(for: change, in: entry)
        case .gitHubIssue(let link) where link.taskID == taskID: change.gitHubIssueWords
        case .relation(let relation): part(for: relation, change, in: entry)
        case .sprintResult(let result): change.after == nil ? nil : result.text(for: taskID)
        default: nil
        }
    }

    /// The subtasks the Task got and lost, e.g. "Added the subtasks T-2, T-3".
    private func subtaskParts(of entry: ActivityEntry) -> [String] {
        var added: [TaskKey] = [], removed: [TaskKey] = []
        for change in entry.changes {
            let before = change.before?.task, after = change.after?.task
            if let after, after.parentID == taskID, before?.parentID != taskID { added.append(after.key) }
            if let before, before.parentID == taskID, after?.parentID != taskID { removed.append(before.key) }
        }
        return [("Added", added), ("Removed", removed)].compactMap { verb, keys in
            guard !keys.isEmpty else { return nil }
            let names = keys.sorted().map(\.description)
            return "\(verb) the subtask\(names.count == 1 ? "" : "s") \(names.joined(separator: ", "))"
        }
    }

    /// E.g. "Added the Relation “blocked by T-2”".
    private func part(for relation: Relation, _ change: RecordChange, in entry: ActivityEntry) -> String? {
        guard let end = relation.end(for: taskID) else { return nil }
        let key = entry.key(of: end.other) ?? state.tasks[end.other]?.key
        return "\(change.after == nil ? "Removed" : "Added") the Relation "
            + "“\(end.kind.name) \(key?.description ?? "a deleted Task")”"
    }

    /// A new Comment and an edit by its author show in the Comment itself.
    private static func part(for change: RecordChange, in entry: ActivityEntry) -> String? {
        switch (change.before?.comment, change.after?.comment) {
        case (nil, let after?): entry.isUndo ? "Brought back the Comment “\(after.excerpt)”" : nil
        case (_?, let after?): entry.actor == after.actor ? nil : "Edited the Comment “\(after.excerpt)”"
        case (let before?, nil): "Deleted the Comment “\(before.excerpt)”"
        case (nil, nil): nil
        }
    }
}
