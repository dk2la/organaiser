import Foundation

/// The end of sprints, and what sprints add up to.
extension TrackerState {
    func sprintPlan(of projectID: Project.ID) -> SprintPlan? { sprintPlans[Sprint.planID(of: projectID)] }

    /// The sprints at `now`.
    /// - Parameter known: those of earlier data, to take when nothing about them changed.
    func sprints(at now: Date, known: SprintIndex? = nil) -> SprintIndex {
        if let known, known.isSame(for: self, at: now) { return known }
        return SprintIndex(self, now: now)
    }

    // MARK: Rollover

    /// Records the result of every sprint that is over at `now` and has Tasks, and returns the results that are new or
    /// corrected. It follows from the data alone, so two devices with the same data get the same results, and on data
    /// that is rolled over it changes nothing.
    ///
    /// A result from another device can be incomplete: it did not have a Task yet, or did not know that one was
    /// finished in time. Only what is certain corrects it (`outcome`); what became of the Tasks later does not.
    mutating func rollOverSprints(at now: Date) -> [SprintResult] {
        record(sprintEnds(of: tasks.values, in: sprints(at: now)), at: now)
    }

    /// The data with the results of all sprints that are over at `now`, and its sprints; nil when none is missing.
    /// - Parameters:
    ///   - earlier: earlier data that was rolled over. Then only what changed since is looked at.
    ///   - sprints: the sprints of this data at `now`.
    func rolledOver(
        at now: Date, since earlier: RolledOver?, _ sprints: SprintIndex
    ) -> (state: TrackerState, sprints: SprintIndex)? {
        let ends = sprintEnds(of: earlier?.changedTasks(in: self, at: now) ?? Array(tasks.values), in: sprints)
        guard !ends.isEmpty else { return nil }
        var state = self
        _ = state.record(ends, at: now)
        return (state, SprintIndex(state, now: now))
    }

    /// The same for data that a command has just changed, which was `earlier` before; this data when none is missing.
    func rolledOver(at now: Date, since earlier: RolledOver?) -> (state: TrackerState, sprints: SprintIndex) {
        let sprints = sprints(at: now, known: earlier?.sprints)
        return rolledOver(at: now, since: earlier, sprints) ?? (self, sprints)
    }

    /// The end of a sprint that is not recorded, or not all of it.
    private struct SprintEnd {
        let sprint: Sprint
        let news: [(task: Task, outcome: SprintOutcome)]
    }

    private func sprintEnds(of tasks: some Sequence<Task>, in index: SprintIndex) -> [SprintEnd] {
        guard !sprintPlans.isEmpty else { return [] }
        let chosen = Dictionary(grouping: tasks.filter { task in
            task.projectID != nil && task.sprintID.flatMap(index.entry)?.sprint.projectID == task.projectID
        }) { $0.sprintID }
        guard !chosen.isEmpty else { return [] }
        var ends: [SprintEnd] = []
        for project in projects.values.filter({ !$0.isInTrash }).sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
            var arriving: [Task] = []
            for entry in index.timelines[project.id]?.entries ?? [] where entry.sprint.phase == .past {
                let record = index.record(of: entry.sprint.id)
                let members = (chosen[entry.sprint.id] ?? []) + arriving
                arriving = []
                var news: [(Task, SprintOutcome)] = []
                for task in members {
                    let recorded = record?.counts == true ? record?.outcomes[task.id] : nil
                    let new = newOutcome(of: task, at: entry, recorded: recorded)
                    if let new { news.append((task, new)) }
                    if (new ?? recorded ?? nil) == .rolledOver { arriving.append(task) }
                }
                guard !news.isEmpty || record?.isExact == false else { continue }
                ends.append(SprintEnd(sprint: entry.sprint, news: news))
            }
        }
        return ends
    }

    /// What became of the Task at the end of a sprint it was in; nil when that is recorded already.
    /// - Parameter recorded: nil without a record, and a nil in it for an outcome that only a later version knows.
    private func newOutcome(
        of task: Task, at entry: SprintTimeline.Entry, recorded: SprintOutcome??
    ) -> SprintOutcome? {
        guard !task.isInTrash, let category = status(of: task)?.category else { return nil }  // Or not synced yet.
        guard let recorded else { return Self.outcome(of: task, in: category, at: entry, recorded: nil) }
        guard let recorded else { return nil }
        let outcome = Self.outcome(of: task, in: category, at: entry, recorded: recorded)
        return outcome == recorded ? nil : outcome
    }

    private mutating func record(_ ends: [SprintEnd], at now: Date) -> [SprintResult] {
        ends.enumerated().map { index, end in
            // In the Activity log sprints that end together are in their order.
            let result = result(of: end, at: now.addingTimeInterval(Double(index) / 1000))
            sprintResults[result.id] = result
            return result
        }
    }

    private func result(of end: SprintEnd, at now: Date) -> SprintResult {
        let sprint = end.sprint
        let old = sprintResults[sprint.id].flatMap { SprintRecord($0, of: sprint).counts ? $0 : nil }
        var tasks = Dictionary((old?.tasks ?? []).map { ($0.id, $0) }) { first, _ in first }
        for (task, outcome) in end.news {
            tasks[task.id] = SprintTask(
                id: task.id, amount: tasks[task.id]?.amount ?? amount(of: task), outcome: outcome,
                wasStarted: status(of: task)?.category == .started)
        }
        let project = projects[sprint.projectID]
        return SprintResult(
            number: sprint.number, projectID: sprint.projectID, startDay: sprint.startDay, endDay: sprint.endDay,
            recordedAt: old?.recordedAt ?? now, isInPoints: old?.isInPoints ?? (project?.estimateSettings != nil),
            tasks: tasks.values.sorted { $0.id.uuidString < $1.id.uuidString })
    }

    /// What became of a Task that is now in `category`. A Task that is reopened after its sprint gets another one, so
    /// an open one here was never finished in it.
    private static func outcome(
        of task: Task, in category: StatusCategory, at entry: SprintTimeline.Entry, recorded: SprintOutcome?
    ) -> SprintOutcome {
        let wasFinished = recorded == .completed || recorded == .canceled
        guard category.isClosed else {
            if let recorded, !wasFinished { return recorded }
            return category == .backlog ? .left : .rolledOver
        }
        guard (task.closedAt ?? .distantPast) < entry.countsUntil else { return recorded ?? .rolledOver }
        return category == .completed ? .completed : .canceled
    }

    /// The Activity log entry that tells the end of a sprint.
    func rolloverEntry(for result: SprintResult) -> ActivityEntry {
        let changes = [RecordChange(before: nil, after: .sprintResult(result))]
        return ActivityEntry(
            id: Sprint.rolloverEntryID(of: result.id), time: result.recordedAt,
            actor: .automatic(rule: .sprintRollover), commandName: SprintRollover.name,
            arguments: SprintRollover(
                projectKey: projects[result.projectID]?.key ?? "", sprint: result.number).arguments,
            changes: changes, relatedTasks: relatedTasks(of: changes))
    }

    // MARK: Sums

    /// What the sprint adds up to; nil when no Task in it counts. One that is over adds up what it had at its end.
    func numbers(of sprint: Sprint, with members: [Task]) -> SprintNumbers? {
        if sprint.phase == .past {
            guard let result = sprintResults[sprint.id] else { return nil }
            return SprintNumbers(result.tasks.compactMap { task in
                TaskProgress.CountedTask(
                    category: task.category, amount: task.amount, isEstimated: result.isInPoints)
            })
        }
        return SprintNumbers(members.compactMap { task in
            status(of: task).map {
                TaskProgress.CountedTask(
                    category: $0.category, amount: amount(of: task), isEstimated: estimateSettings(for: task) != nil)
            }
        })
    }

    // MARK: Rules

    /// A Project that would be gone while its sprints are here, or nil (see `ruleViolation`).
    var sprintPlanProblem: String? {
        sprintPlans.values.contains { projects[$0.projectID] == nil } ? "the Project has sprints." : nil
    }

    /// Why this data changes sprints that started or ended after `entry`, which is being undone, or nil.
    func sprintProblem(since earlier: TrackerState, undoing entry: ActivityEntry, at now: Date) -> String? {
        for case .sprintPlan(let plan)? in entry.changes.map({ $0.after ?? $0.before }) {
            let started = earlier.sprintPlans[plan.id].map { SprintTimeline($0, now: now).entries } ?? []
            let restored = sprintPlans[plan.id].map { SprintTimeline($0, now: now).entries.map(\.sprint) } ?? []
            for started in started where !restored.contains(started.sprint) {
                if started.startsAt > entry.time, started.startsAt <= now {
                    return "\(started.sprint.name) has started since."
                }
                if started.endsAt > entry.time, started.endsAt <= now {
                    return "\(started.sprint.name) has ended since."
                }
            }
        }
        return nil
    }
}

extension SprintTask {
    var category: StatusCategory {
        switch outcome.known {
        case .completed: .completed
        case .canceled: .canceled
        case .rolledOver, .left, nil: wasStarted ? .started : .unstarted
        }
    }
}

extension SprintNumbers {
    /// Adds up Tasks the way progress does (`TaskProgress`); nil when none counts.
    init?(_ tasks: [TaskProgress.CountedTask]) {
        guard let progress = TaskProgress(of: tasks) else { return nil }
        let started = tasks.filter { $0.category == .started }
        self.init(
            scope: progress.total, started: progress.isInPoints ? started.reduce(0) { $0 + $1.amount } : started.count,
            completed: progress.completed, isInPoints: progress.isInPoints)
    }
}

/// The arguments in the Activity log entry of a rollover. It is no command: only the app rolls sprints over
/// (`CommandLayer.rollOverSprints`).
struct SprintRollover: Codable {
    static let name = "roll_over_sprint"

    var projectKey: String
    var sprint: Int

    var arguments: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(self)).flatMap { String(bytes: $0, encoding: .utf8) } ?? "{}"
    }
}
