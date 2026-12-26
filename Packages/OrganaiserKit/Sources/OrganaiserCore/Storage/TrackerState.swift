import Foundation

/// All Tracker data in memory, as commands read and change it.
///
/// Commands mutate a copy; the command layer diffs it against the original to find
/// what changed, persists that and records it in the Activity log. A command therefore
/// cannot forget to log or to save.
public struct TrackerState: Sendable, Equatable {
    public internal(set) var statuses: [Status.ID: Status] = [:]
    public internal(set) var tasks = TaskTable() {
        didSet { lastInOrder = LastInOrder() }  // Without `oldValue`, so that a change does not copy the Tasks.
    }
    /// The last place in the Manual order, while `add` knows it: looking for it reads every Task.
    var lastInOrder = LastInOrder()
    public internal(set) var projects: [Project.ID: Project] = [:]
    public internal(set) var notes: [Note.ID: Note] = [:]
    /// All labels by id, also those merged into another one (see `TrackerState+Labels`).
    public internal(set) var labels: [TaskLabel.ID: TaskLabel] = [:]
    /// Epics of Projects, and their milestones by their own ids (see `TrackerState+Epics`).
    public internal(set) var epics: [Epic.ID: Epic] = [:]
    public internal(set) var milestones: [Milestone.ID: Milestone] = [:]
    /// How Projects plan in sprints, and what those that are over contained (see `TrackerState+Sprints`).
    public internal(set) var sprintPlans: [SprintPlan.ID: SprintPlan] = [:]
    public internal(set) var sprintResults: [Sprint.ID: SprintResult] = [:]
    /// Comments on Tasks. One whose Task is not here yet is kept, and is in no list.
    public internal(set) var comments: [Comment.ID: Comment] = [:]
    /// Relations between Tasks, also those with a Task in Trash (see `TrackerState+Relations`).
    public internal(set) var relations: [Relation.ID: Relation] = [:]
    /// Links of Tasks to pull requests, and which ones the user removed (see `TrackerState+GitHub`).
    public internal(set) var gitHubLinks: [GitHubLink.ID: GitHubLink] = [:]
    public internal(set) var gitHubLinkRemovals: [GitHubLink.ID: GitHubLinkRemoval] = [:]
    /// The issues on GitHub that Tasks follow, also those whose Task was deleted (see `TrackerState+GitHubIssues`).
    public internal(set) var gitHubIssues: [GitHubIssueLink.ID: GitHubIssueLink] = [:]
    /// The repositories that Projects are connected to.
    public internal(set) var repositories: [ConnectedRepository.ID: ConnectedRepository] = [:]
    /// Where Tasks go when something happens to their pull requests (see `TrackerState+StatusRules`).
    public internal(set) var statusRules: [StatusRule.ID: StatusRule] = [:]
    public internal(set) var taskKeyCounters: [String: TaskKeyCounter] = [:]
    /// Captures and what was found in Notes, with their Proposals.
    public internal(set) var captures: [Capture.ID: Capture] = [:]
    public internal(set) var taskDrafts: [TaskDraft.ID: TaskDraft] = [:]
    public internal(set) var savedViews: [SavedView.ID: SavedView] = [:]
    /// The Agents that have connected. Kept out of the diff: that is no change by an Actor.
    var connectedAgents: [ConnectedAgent.ID: ConnectedAgent] = [:]
    /// Kept out of the diff: the command layer appends to it.
    var log = ActivityLog()
    /// The entries of the Activity log, oldest first.
    public var activityLog: [ActivityEntry] { log.entries }

    /// The Statuses of Projects that this device worked out and has not saved (see `TrackerState+StatusSets`).
    var unsavedStatuses: Set<Status.ID> = []
    /// The stored times of Tasks that are shown with others (see `TrackerState+ClosingTimes`).
    var storedClosingTimes: [Task.ID: StoredClosingTimes] = [:]
    /// Which Notes are worked out from Captures (see `TrackerState+CaptureNotes`).
    var captureNotes = CaptureNotes()

    init(records: [TrackerRecord]) {
        var entries: [ActivityEntry] = []
        for record in records {
            switch record {
            case .activityEntry(let entry): entries.append(entry)
            case .connectedAgent(let agent): connectedAgents[agent.id] = agent
            default: setRecord(record, for: record.id)
            }
        }
        log = ActivityLog(entries)
        tasks.settle()
    }

    /// Projects not in Trash, sorted by name, then key.
    public var orderedProjects: [Project] {
        projects.values.filter { !$0.isInTrash }.sorted {
            ($0.name.localizedLowercase, $0.key) < ($1.name.localizedLowercase, $1.key)
        }
    }

    /// The Project with this Project key, compared case-insensitively, also when it is in Trash
    /// (a Project in Trash keeps its key).
    public func project(withKey key: String) -> Project? {
        let wanted = key.trimmed.uppercased()
        return projects.values.first { $0.key.uppercased() == wanted }
    }

    /// Every record except Activity log entries and connected Agents, keyed by ID: what commands change and undo
    /// restores.
    var undoableRecords: [TrackerRecordID: TrackerRecord] {
        let records = changes(since: TrackerState(records: [])).compactMap(\.after)
        return Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
    }

    /// Puts `record` in place of the record with `id`, or removes that record when `record` is nil.
    /// Activity log entries and connected Agents are not handled here: only the command layer and sync add them.
    mutating func setRecord( // swiftlint:disable:this cyclomatic_complexity
        _ record: TrackerRecord?, for id: TrackerRecordID
    ) {
        switch id.kind {
        case .status: Self.set(&statuses, name: id.name, to: record?.status)
        case .task:
            guard let task = UUID(uuidString: id.name) else { return }
            tasks[task] = record?.task
            storedClosingTimes[task] = nil
        case .project: Self.set(&projects, name: id.name, to: record?.project)
        case .note:
            Self.set(&notes, name: id.name, to: record?.note)
            if let note = UUID(uuidString: id.name) { noteChanged(note) }
        case .label: Self.set(&labels, name: id.name, to: record?.label)
        case .epic: Self.set(&epics, name: id.name, to: record?.epic)
        case .milestone: Self.set(&milestones, name: id.name, to: record?.milestone)
        case .comment: Self.set(&comments, name: id.name, to: record?.comment)
        case .relation: Self.set(&relations, name: id.name, to: record?.relation)
        case .taskKeyCounter: taskKeyCounters[id.name] = record?.taskKeyCounter
        case .sprintPlan, .sprintResult, .capture, .savedView, .taskDraft: setRecordBesideTasks(record, for: id)
        case .gitHubLink, .gitHubLinkRemoval, .gitHubIssue, .repository, .statusRule:
            setGitHubRecord(record, for: id)
        case .activityEntry, .connectedAgent: break
        }
    }

    /// `setRecord` for the kinds that no Task refers to.
    private mutating func setRecordBesideTasks(_ record: TrackerRecord?, for id: TrackerRecordID) {
        switch id.kind {
        case .sprintPlan: Self.set(&sprintPlans, name: id.name, to: record?.sprintPlan)
        case .sprintResult: Self.set(&sprintResults, name: id.name, to: record?.sprintResult)
        case .capture: Self.set(&captures, name: id.name, to: record?.capture)
        case .savedView: Self.set(&savedViews, name: id.name, to: record?.savedView)
        case .taskDraft: Self.set(&taskDrafts, name: id.name, to: record?.taskDraft)
        default: break
        }
    }

    /// `setRecord` for what is known of GitHub.
    private mutating func setGitHubRecord(_ record: TrackerRecord?, for id: TrackerRecordID) {
        switch id.kind {
        case .gitHubLink: Self.set(&gitHubLinks, name: id.name, to: record?.gitHubLink)
        case .gitHubLinkRemoval: Self.set(&gitHubLinkRemovals, name: id.name, to: record?.gitHubLinkRemoval)
        case .gitHubIssue: Self.set(&gitHubIssues, name: id.name, to: record?.gitHubIssue)
        case .repository: Self.set(&repositories, name: id.name, to: record?.repository)
        case .statusRule: Self.set(&statusRules, name: id.name, to: record?.statusRule)
        default: break
        }
    }

    private static func set<Value>(_ values: inout [UUID: Value], name: String, to value: Value?) {
        guard let key = UUID(uuidString: name) else { return }
        values[key] = value
    }

    /// The record changes that turn `old` into `self` (Activity log excluded).
    ///
    /// It runs after every command, so it looks closely only at the kinds of records that something was written to, and
    /// makes records only of what changed.
    func changes(since old: TrackerState) -> [RecordChange] {
        var changes: [RecordChange] = []
        for id in tasks.ids(changedSince: old.tasks) {
            let (before, after) = (old.tasks[id], tasks[id])
            guard before != after else { continue }
            changes.append(RecordChange(before: before.map(TrackerRecord.task), after: after.map(TrackerRecord.task)))
        }
        func add<ID: Hashable, Value: Equatable>(
            _ values: KeyPath<TrackerState, [ID: Value]>, _ record: (Value) -> TrackerRecord
        ) {
            let (before, after) = (old[keyPath: values], self[keyPath: values])
            // Quick for a dictionary that is still the same one.
            guard before != after else { return }
            for (id, value) in after where before[id] != value {
                changes.append(RecordChange(before: before[id].map(record), after: record(value)))
            }
            for (id, value) in before where after[id] == nil {
                changes.append(RecordChange(before: record(value), after: nil))
            }
        }
        add(\.statuses, TrackerRecord.status)
        add(\.projects, TrackerRecord.project)
        add(\.notes, TrackerRecord.note)
        add(\.labels, TrackerRecord.label)
        add(\.epics, TrackerRecord.epic)
        add(\.milestones, TrackerRecord.milestone)
        add(\.sprintPlans, TrackerRecord.sprintPlan)
        add(\.sprintResults, TrackerRecord.sprintResult)
        add(\.comments, TrackerRecord.comment)
        add(\.relations, TrackerRecord.relation)
        add(\.gitHubLinks, TrackerRecord.gitHubLink)
        add(\.gitHubLinkRemovals, TrackerRecord.gitHubLinkRemoval)
        add(\.gitHubIssues, TrackerRecord.gitHubIssue)
        add(\.repositories, TrackerRecord.repository)
        add(\.statusRules, TrackerRecord.statusRule)
        add(\.taskKeyCounters, TrackerRecord.taskKeyCounter)
        add(\.captures, TrackerRecord.capture)
        add(\.taskDrafts, TrackerRecord.taskDraft)
        add(\.savedViews, TrackerRecord.savedView)
        return changes.map { change in
            let id = (change.after ?? change.before)?.id
            return (kind: id?.kind.rawValue ?? "", name: id?.name ?? "", change: change)
        }.sorted { ($0.kind, $0.name) < ($1.kind, $1.name) }.map(\.change)
    }

    /// Takes over what a command did to a copy of the data, which can have changed since: its changes, the Statuses
    /// that are saved with them and its Activity log entry (nil for none), in place of the one it went on with.
    mutating func take(
        _ changes: [RecordChange], saving saved: [Status], entry: ActivityEntry?, insteadOf earlier: ActivityEntry.ID?
    ) {
        for change in changes {
            // A change always has a before or an after value.
            guard let id = (change.after ?? change.before)?.id else { continue }
            setRecord(change.after, for: id)
        }
        unsavedStatuses.subtract(saved.map(\.id))
        if let earlier { log.remove(earlier) }
        if let entry { log.append(entry) }
        tasks.settle()
    }

    /// The Tasks that records of `changes` belong to, and the parents that Tasks got or lost, that did not change
    /// themselves; nil when there are none.
    func relatedTasks(of changes: [RecordChange]) -> [RelatedTask]? {
        let records = changes.compactMap { $0.after ?? $0.before }
        let parents = changes.map { [$0.before?.task?.parentID, $0.after?.task?.parentID] }
            .filter { $0[0] != $0[1] }.flatMap { $0.compactMap(\.self) }
        let owners = Set(records.flatMap(\.taskIDs) + parents).subtracting(records.compactMap { $0.task?.id })
        let related = owners.compactMap { tasks[$0] }.map { RelatedTask(id: $0.id, key: $0.key) }
        return related.isEmpty ? nil : related.sorted { $0.id.uuidString < $1.id.uuidString }
    }
}
