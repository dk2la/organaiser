import Foundation

/// Epics, their milestones and the Tasks in them.
///
/// A Task holds the ids of its epic and its milestone, and what they stand for is worked out when it is read, as with
/// labels: they can arrive after the Task, and deleting one changes no Task, so undo gives it back to all of them. Two
/// devices can also leave ids that do not fit together. The epic counts only in its own Project, and the milestone
/// only in the epic the Task shows, so every device shows the same valid pair whatever it received first.
extension TrackerState {
    // MARK: Reading

    /// The epics of the Project, in the user's order.
    func epics(of projectID: Project.ID) -> [Epic] {
        epics.values.filter { $0.projectID == projectID }.inOwnOrder()
    }

    /// The milestones of the epic, in the user's order.
    func milestones(of epicID: Epic.ID) -> [Milestone] {
        milestones.values.filter { $0.epicID == epicID }.inOwnOrder()
    }

    /// The epic to show for `task`.
    func epic(of task: Task) -> Epic? {
        task.epicID.flatMap { epics[$0] }.flatMap { $0.projectID == task.projectID ? $0 : nil }
    }

    /// The milestone to show for `task`: always one of its epic.
    func milestone(of task: Task) -> Milestone? {
        guard let milestone = task.milestoneID.flatMap({ milestones[$0] }), milestone.epicID == epic(of: task)?.id
        else { return nil }
        return milestone
    }

    /// `task` with the epic and the milestone to show only, for results.
    func withVisibleEpic(_ task: Task) -> Task {
        guard task.epicID != nil || task.milestoneID != nil else { return task }
        let ids = (milestone(of: task)?.id, epic(of: task)?.id)
        guard ids != (task.milestoneID, task.epicID) else { return task }
        var task = task
        (task.milestoneID, task.epicID) = ids
        return task
    }

    /// The epics with their milestones and progress. Tasks in Trash do not count.
    func details(of epics: [Epic]) -> [EpicDetails] {
        let inEpics = tasks.values.filter { $0.epicID != nil && !$0.isInTrash }
        let tasksByEpic = Dictionary(grouping: inEpics) { epic(of: $0)?.id }
        return epics.map { epic in
            let own = tasksByEpic[epic.id] ?? []
            let byMilestone = Dictionary(grouping: own) { milestone(of: $0)?.id }
            return EpicDetails(epic: epic, progress: progress(of: own), milestones: milestones(of: epic.id).map {
                MilestoneDetails(milestone: $0, progress: progress(of: byMilestone[$0.id] ?? []))
            })
        }
    }

    // MARK: Rules

    /// Why the epics break a rule that commands keep, or nil (see `ruleViolation`).
    var epicProblem: String? {
        if let epic = epics.values.filter({ projects[$0.projectID] == nil }).min(by: { $0.name < $1.name }) {
            return "the Project still has epics, such as “\(epic.name)”."
        }
        let names = Dictionary(grouping: epics.values) { [$0.projectID.uuidString, $0.name.lowercased()] }
        let repeated = names.values.filter { $0.count > 1 }.compactMap { $0.inOwnOrder().first }
        if let epic = repeated.min(by: { $0.name < $1.name }) {
            return "two epics of Project \(projects[epic.projectID]?.key ?? "") would be named “\(epic.name)”."
        }
        let milestonesByName = Dictionary(grouping: milestones.values) { [$0.epicID.uuidString, $0.name.lowercased()] }
        let repeatedMilestones = milestonesByName.values.filter { $0.count > 1 }.compactMap { $0.inOwnOrder().first }
        return repeatedMilestones.min { $0.name < $1.name }.map { milestone in
            "two milestones of the epic “\(epics[milestone.epicID]?.name ?? "")” would be named “\(milestone.name)”."
        }
    }

    /// Why this data refers to an epic or a milestone that does not exist, or nil. What was missing in `earlier`
    /// does not count, nor does a Task that comes back as a whole.
    func missingEpicProblem(since earlier: TrackerState) -> String? {
        let orphaned = milestones.values.filter { milestone in
            epics[milestone.epicID] == nil
                && (earlier.epics[milestone.epicID] != nil || earlier.milestones[milestone.id] != milestone)
        }
        if let milestone = orphaned.min(by: { $0.name < $1.name }) {
            return earlier.epics[milestone.epicID] != nil
                ? "the epic still has milestones, such as “\(milestone.name)”."
                : "the epic of the milestone “\(milestone.name)” was deleted."
        }
        let changed = tasks.values.compactMap { task -> (key: String, what: String)? in
            guard let before = earlier.tasks[task.id] else { return nil }
            if let id = task.epicID, id != before.epicID, epics[id] == nil { return (task.key.description, "an epic") }
            guard let id = task.milestoneID, id != before.milestoneID, milestones[id] == nil else { return nil }
            return (task.key.description, "a milestone")
        }
        return changed.min { $0.key < $1.key }.map { "Task \($0.key) would get \($0.what) that does not exist." }
    }
}
