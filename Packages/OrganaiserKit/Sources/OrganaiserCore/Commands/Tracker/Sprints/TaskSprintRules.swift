import Foundation

/// The sprints a command can name without knowing their numbers. They move on with the time.
enum RelativeSprint: String, CaseIterable {
    case current
    case next
    case previous

    /// The name shown to the user.
    var name: String {
        switch self {
        case .current: "Current sprint"
        case .next: "Next sprint"
        case .previous: "Previous sprint"
        }
    }

    var phase: SprintPhase {
        switch self {
        case .current: .current
        case .next: .upcoming
        case .previous: .past
        }
    }
}

/// How Tasks get a sprint.
extension CommandContext {
    /// Sets the sprint of `task`, which has its new Project and Status already, to the one `reference` means. Without
    /// one, and when it is not cleared, it stays.
    mutating func setSprint(
        of task: inout Task, to reference: String?, clearing: Set<ClearableTaskField> = []
    ) throws(CommandError) {
        let reference = try clearing.value(of: .sprint, given: reference, current: nil)
        guard reference != nil || clearing.contains(.sprint) else { return }
        settledSprints.insert(task.id)
        guard let reference else {
            task.sprintID = nil
            return
        }
        let index = sprints()
        let project = task.projectID.flatMap { state.projects[$0] }
        let entry = try index.entry(for: reference, in: project)
        // What the Task has already is no change, also when nobody could give it any more.
        guard index.entry(of: task)?.sprint.id != entry.sprint.id else { return }
        if entry.sprint.phase == .past {
            let isFinished = state.status(of: task)?.category.isClosed ?? false
            guard isFinished, task.closedAt.map({ $0 < entry.countsUntil }) ?? false else {
                throw .validation(field: "sprint", message: """
                    \(entry.sprint.name) is over: it only takes Tasks that were finished before the next one started. \
                    Give current or next.
                    """)
            }
        }
        task.sprintID = entry.sprint.id
    }

    /// The sprint that `task`, a new subtask of `parent`, takes from it: only in the same Project and when it is to be
    /// worked on, and never one that is over.
    mutating func sprint(sharedBy parent: Task, withNew task: Task) -> Sprint.ID? {
        guard parent.projectID == task.projectID, let category = state.status(of: task)?.category,
              category == .unstarted || category == .started,
              let sprint = sprints().sprint(of: parent), sprint.phase != .past else { return nil }
        return sprint.id
    }

    /// What a new Status means for the sprints of the Tasks that this command changed since `earlier`, unless it was
    /// asked for a sprint:
    ///
    /// - A Task that was finished in a sprint that is over and is opened again goes to the sprint of now, or to none
    ///   when it is in Backlog. So that sprint keeps what was finished in it.
    /// - A Task without a sprint joins the current one when it is started or completed, where the Project wants that.
    ///   In a cooldown one that is started joins the next, and one that is completed the one before.
    mutating func joinSprints(since earlier: TrackerState) {
        guard !state.sprintPlans.isEmpty else { return }
        let index = sprints()
        // Another category follows from a change of the Task or of a Status.
        let changed = state.statuses == earlier.statuses
            ? state.tasks.ids(changedSince: earlier.tasks) : Set(state.tasks.keys)
        for id in changed where !settledSprints.contains(id) {
            guard var task = state.tasks[id], !task.isInTrash,
                  let timeline = task.projectID.flatMap({ index.timelines[$0] }),
                  let plan = task.projectID.flatMap(state.sprintPlan(of:)),
                  let category = state.status(of: task)?.category else { continue }
            let old = earlier.tasks[task.id].flatMap(earlier.status(of:))?.category
            guard old != category else { continue }
            let entry = index.entry(of: task)
            if old?.isClosed == true, !category.isClosed, entry?.sprint.phase == .past {
                task.sprintID = category == .backlog ? nil : timeline.openID
            } else if entry == nil, timeline.isOn {
                switch category {
                case .started where plan.addsStarted: task.sprintID = timeline.open?.sprint.id ?? task.sprintID
                case .completed where plan.addsCompleted:
                    task.sprintID = timeline.entry(countingAt: now)?.sprint.id ?? task.sprintID
                default: continue
                }
            }
            state.tasks[task.id] = task
        }
    }
}

extension SprintIndex {
    /// The sprint of the Project that `reference` means.
    fileprivate func entry(
        for reference: String, in project: Project?
    ) throws(CommandError) -> SprintTimeline.Entry {
        guard let project else {
            throw .validation(
                field: "sprint", message: "Only Tasks of a Project can be in a sprint: give a projectKey too.")
        }
        guard let timeline = timelines[project.id], timeline.isOn else {
            throw .validation(field: "sprint", message: """
                Project \(project.key) does not use sprints. set_up_sprints switches them on.
                """)
        }
        let entry = try timeline.entry(for: reference, in: project)
        guard entry.sprint.number <= timeline.lastPlannedNumber else {
            throw .validation(field: "sprint", message: """
                Project \(project.key) plans up to \(Sprint.name(timeline.lastPlannedNumber)). set_up_sprints with \
                more upcomingSprints lets you plan further.
                """)
        }
        return entry
    }
}

extension SprintTimeline {
    /// The sprint that `reference` means, also one that is over and one further ahead than can be planned.
    func entry(for reference: String, in project: Project) throws(CommandError) -> Entry {
        let text = reference.trimmed
        if let relative = RelativeSprint(rawValue: text.lowercased()) {
            if let entry = entry(relative) { return entry }
            let next = next.map { " \($0.sprint.name) starts on \($0.sprint.startDay)." } ?? ""
            throw .validation(
                field: "sprint", message: "Project \(project.key) has no \(relative.rawValue) sprint now.\(next)")
        }
        let number = Int(text.lowercased().hasPrefix("sprint") ? String(text.dropFirst(6)).trimmed : text)
        let id = UUID(uuidString: text)
        guard let entry = entries.first(where: { $0.sprint.number == number || $0.sprint.id == id }) else {
            throw .validation(field: "sprint", message: """
                There is no sprint “\(text)” in Project \(project.key). Give current or next, or a sprint that \
                list_sprints shows.
                """)
        }
        return entry
    }
}

extension TaskFields {
    /// The fields with the id of the sprint, for a draft; relative ones stay, because they move on with the time.
    mutating func useSprintID(in project: Project?, _ sprints: SprintIndex) {
        guard let sprint, RelativeSprint(rawValue: sprint.trimmed.lowercased()) == nil,
              let entry = try? sprints.entry(for: sprint, in: project) else { return }
        self.sprint = entry.sprint.id.uuidString
    }
}
