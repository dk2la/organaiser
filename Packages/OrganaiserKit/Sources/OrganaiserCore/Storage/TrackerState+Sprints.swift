import Foundation

/// The end of sprints, and what sprints add up to.
extension TrackerState {
    func sprintPlan(of projectID: Project.ID) -> SprintPlan? { sprintPlans[Sprint.planID(of: projectID)] }

    // MARK: Rollover

    /// Records the result of every sprint that is over at `now` and has Tasks, and returns the results that are new or
    /// corrected. It follows from the data alone, so two devices with the same data get the same results, and on data
    /// that is rolled over it changes nothing.
    ///
    /// A result from another device can be incomplete: it did not have a Task yet, or did not know that one was
    /// finished in time. Only what is certain corrects it (`outcome`); what became of the Tasks later does not.
    /// - Parameter known: the sprints at `now`, when they are known already.
    mutating func rollOverSprints(at now: Date, sprints known: SprintIndex? = nil) -> [SprintResult] {
        guard !sprintPlans.isEmpty else { return [] }
        let index = known ?? SprintIndex(self, now: now)
        let chosen = Dictionary(grouping: tasks.values.filter { task in
            task.projectID != nil && task.sprintID.flatMap(index.entry)?.sprint.projectID == task.projectID
        }) { $0.sprintID }
        guard !chosen.isEmpty else { return [] }
        var changed: [SprintResult] = []
        for project in projects.values.filter({ !$0.isInTrash }).sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
            var arriving: [Task] = []
            for entry in index.timelines[project.id]?.entries ?? [] where entry.sprint.phase == .past {
                let members = (chosen[entry.sprint.id] ?? []) + arriving
                // In the Activity log sprints that end together are in their order.
                let time = now.addingTimeInterval(Double(changed.count) / 1000)
                let result = result(of: entry, with: members, at: time)
                let goingOn = Set(result.tasks.filter { $0.outcome.known == .rolledOver }.map(\.id))
                arriving = members.filter { goingOn.contains($0.id) }
                guard result != sprintResults[result.id], !result.tasks.isEmpty else { continue }
                sprintResults[result.id] = result
                changed.append(result)
            }
        }
        return changed
    }

    private func result(of entry: SprintTimeline.Entry, with members: [Task], at now: Date) -> SprintResult {
        let sprint = entry.sprint
        // One that was recorded for an earlier end, before the sprints were switched on again by undo, does not count.
        let old = sprintResults[sprint.id].flatMap { $0.endDay >= sprint.endDay ? $0 : nil }
        var tasks = Dictionary((old?.tasks ?? []).map { ($0.id, $0) }) { first, _ in first }
        for task in members where !task.isInTrash {
            guard let category = status(of: task)?.category else { continue }  // Not synced yet.
            let recorded = tasks[task.id]
            let outcome = Self.outcome(of: task, in: category, at: entry, recorded: recorded?.outcome.known)
            if let recorded, recorded.outcome.known == outcome || recorded.outcome.known == nil { continue }
            tasks[task.id] = SprintTask(
                id: task.id, amount: recorded?.amount ?? amount(of: task), outcome: outcome,
                wasStarted: category == .started)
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
