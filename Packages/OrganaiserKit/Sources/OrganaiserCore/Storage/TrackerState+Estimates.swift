import Foundation

/// Estimates and what they add up to.
///
/// A Task stores points, whatever the scale of its Project is. Whether they show and what they are called follows from
/// the Project when they are read. So switching estimates off, another scale and a move to another Project change no
/// Task, and a value from one device and a setting from another always fit together.
extension TrackerState {
    /// How the Task is estimated; nil when its Project does not use estimates or it has no Project.
    func estimateSettings(for task: Task) -> EstimateSettings? {
        task.projectID.flatMap { projects[$0]?.estimateSettings }
    }

    /// The estimate to show for `task`.
    func estimate(of task: Task) -> EstimateValue? {
        guard let points = task.estimate else { return nil }
        return estimateSettings(for: task)?.value(of: points)
    }

    /// `task` without an estimate that is not to be shown, for results.
    func withVisibleEstimate(_ task: Task) -> Task {
        guard task.estimate != nil, estimateSettings(for: task) == nil else { return task }
        var task = task
        task.estimate = nil
        return task
    }

    // MARK: Counting

    /// How much `task` counts for in sums, progress and sprints: its points in a Project with estimates, where one
    /// without an estimate counts as 1 or not at all, and otherwise 1. Everything that adds up Tasks asks here.
    func amount(of task: Task) -> Int {
        guard let settings = estimateSettings(for: task) else { return 1 }
        return task.estimate ?? (settings.countsUnestimated ? 1 : 0)
    }

    /// The sum for a group of Tasks, of any Projects: points add up across scales. nil when none of them is of a
    /// Project with estimates; then their number says it all.
    func points(of tasks: some Collection<Task>) -> Int? {
        // Quick where no Project uses estimates.
        guard projects.values.contains(where: { $0.estimateSettings != nil }),
              tasks.contains(where: { estimateSettings(for: $0) != nil }) else { return nil }
        return tasks.reduce(0) { $0 + amount(of: $1) }
    }
}

/// A result of a command that has Tasks in it as they are stored. `CommandLayer` takes out of them what must not show.
protocol HoldsTasks {
    mutating func changeTasks(_ change: (Task) -> Task)
}

extension TrackerState {
    /// `output` without the estimates of Tasks whose Projects do not use them, and with the sprints they are in at
    /// `now`, also when that follows from the command (see `CommandContext.joinSprints`).
    /// - Parameter known: the sprints at `now`, when they are known already.
    func withVisibleValues<Output>(_ output: Output, at now: Date, sprints known: SprintIndex?) -> Output {
        guard var result = output as? any HoldsTasks else { return output }
        let sprints = known ?? sprintsAfterRollover(at: now)
        result.changeTasks { task in
            var task = withVisibleEstimate(task)
            let sprint = sprints.sprint(of: tasks[task.id] ?? task)?.id
            if sprint != task.sprintID { task.sprintID = sprint }
            return task
        }
        return result as? Output ?? output
    }

    private func sprintsAfterRollover(at now: Date) -> SprintIndex {
        var state = self
        _ = state.rollOverSprints(at: now)
        return SprintIndex(state, now: now)
    }
}

extension Task: HoldsTasks {
    mutating func changeTasks(_ change: (Task) -> Task) { self = change(self) }
}

extension Array: HoldsTasks where Element: HoldsTasks {
    mutating func changeTasks(_ change: (Task) -> Task) {
        for index in indices { self[index].changeTasks(change) }
    }
}

extension TaskSearchResult: HoldsTasks {
    mutating func changeTasks(_ change: (Task) -> Task) { task = change(task) }
}

extension PlannedDay: HoldsTasks {
    mutating func changeTasks(_ change: (Task) -> Task) { tasks.changeTasks(change) }
}

extension NoteDetails: HoldsTasks {
    mutating func changeTasks(_ change: (Task) -> Task) { tasks.changeTasks(change) }
}
