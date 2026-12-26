import Foundation

/// The sprints of one Project at one moment, worked out from its plan.
struct SprintTimeline {
    struct Entry {
        let sprint: Sprint
        let startsAt: Date
        /// The first moment after the sprint.
        let endsAt: Date
        /// Until when a Task counts as finished in it: the start of the next sprint, because Tasks finished in the
        /// cooldown count for the sprint before it.
        fileprivate(set) var countsUntil: Date
        let zone: TimeZone
    }

    /// Whether the Project uses sprints now. Those it had are here in any case.
    let isOn: Bool
    let settings: SprintSettings?
    /// By number: every sprint that has started, and as many upcoming ones as can be planned at most.
    private(set) var entries: [Entry] = []
    private let upcomingCount: Int

    init(_ plan: SprintPlan, now: Date) {
        isOn = plan.isOn
        settings = plan.settings
        upcomingCount = plan.upcomingSprints
        for rhythm in plan.rhythms {
            var number = rhythm.firstNumber
            var upcoming = 0
            while number <= rhythm.lastNumber ?? .max, upcoming < SprintPlan.upcomingAllowed.upperBound {
                let entry = Self.entry(
                    number, in: rhythm, of: plan.projectID, notBefore: entries.last?.endsAt, now: now)
                // A rhythm that is over has all its sprints, also when the clock of this device is behind.
                if rhythm.lastNumber == nil, entry.sprint.phase == .upcoming { upcoming += 1 }
                entries.append(entry)
                number += 1
            }
        }
        for index in entries.indices.dropLast() where entries[index].countsUntil < entries[index + 1].startsAt {
            guard !plan.rhythms.contains(where: {
                $0.lastNumber == entries[index].sprint.number && $0.stoppedAt != nil
            }) else { continue }
            entries[index].countsUntil = entries[index + 1].startsAt
        }
    }

    /// `earliest` is the end of the sprint before: with another time zone since then a sprint can start some hours into
    /// its first day.
    private static func entry(
        _ number: Int, in rhythm: SprintRhythm, of projectID: Project.ID, notBefore earliest: Date?, now: Date
    ) -> Entry {
        let zone = rhythm.zone
        let startDay = rhythm.startDay(of: number)
        var endDay = startDay.adding(days: rhythm.lengthInDays - 1)
        let startsAt = max(startDay.start(in: zone), earliest ?? .distantPast)
        var endsAt = endDay.adding(days: 1).start(in: zone)
        var countsUntil = endsAt
        if number == rhythm.lastNumber, let stoppedAt = rhythm.stoppedAt {
            countsUntil = stoppedAt
            if stoppedAt < endsAt {
                endsAt = stoppedAt
                endDay = min(endDay, Day(containing: stoppedAt, in: zone))
            }
        }
        let phase: SprintPhase = now < startsAt ? .upcoming : now < endsAt ? .current : .past
        return Entry(
            sprint: Sprint(number: number, of: projectID, from: startDay, to: endDay, phase: phase),
            startsAt: startsAt, endsAt: endsAt, countsUntil: countsUntil, zone: zone)
    }

    var current: Entry? { entries.last { $0.sprint.phase == .current } }
    var previous: Entry? { entries.last { $0.sprint.phase == .past } }
    var next: Entry? { entries.first { $0.sprint.phase == .upcoming } }

    /// The sprint that work goes into now: the current one, or in a cooldown the next.
    var open: Entry? { current ?? (previous == nil ? nil : next) }

    /// The same as an id, also while there is no such sprint: the open Tasks of the last one are in the next one once
    /// the Project uses sprints again.
    var openID: Sprint.ID? {
        open?.sprint.id ?? entries.last.map { Sprint.id($0.sprint.number + 1, of: $0.sprint.projectID) }
    }

    /// The number of the last sprint that Tasks can be planned for.
    var lastPlannedNumber: Int {
        let upcoming = entries.filter { $0.sprint.phase == .upcoming }.prefix(upcomingCount).last
        return (upcoming ?? entries.last)?.sprint.number ?? 0
    }

    func entry(_ relative: RelativeSprint) -> Entry? {
        switch relative {
        case .current: current
        case .next: next
        case .previous: previous
        }
    }

    /// The sprint that a Task finished at `now` counts for: the current one, or in a cooldown the one before.
    func entry(countingAt now: Date) -> Entry? {
        current ?? previous.flatMap { now < $0.countsUntil ? $0 : nil }
    }

    /// The sprints to show: those that have started, as many upcoming ones as are planned, and any with Tasks.
    func shown(with used: Set<Sprint.ID>) -> [Sprint] {
        let last = lastPlannedNumber
        return entries.map(\.sprint).filter { $0.number <= last || used.contains($0.id) }
    }
}

/// The result of a sprint, to look up Tasks in.
struct SprintRecord {
    /// nil for an outcome that only a later version knows.
    let outcomes: [Task.ID: SprintOutcome?]
    /// Whether it is about the sprint as it is. One that was recorded for an earlier end, before the sprints were
    /// switched on again by undo, does not count.
    let counts: Bool
    /// Whether the rollover would write the same, unless something became of another Task.
    let isExact: Bool

    init(_ result: SprintResult, of sprint: Sprint?) {
        outcomes = Dictionary(result.tasks.map { ($0.id, $0.outcome.known) }) { first, _ in first }
        counts = sprint.map { result.endDay >= $0.endDay } ?? false
        let isInOrder = zip(result.tasks, result.tasks.dropFirst()).allSatisfy { $0.id < $1.id }
        isExact = !counts || result.tasks.isEmpty
            || isInOrder && result.startDay == sprint?.startDay && result.endDay == sprint?.endDay
    }
}

/// The sprints of all Projects at one moment, and which of them each Task is in.
struct SprintIndex {
    private(set) var timelines: [Project.ID: SprintTimeline]
    private var places: [Sprint.ID: (project: Project.ID, index: Int)] = [:]
    private var records: [Sprint.ID: SprintRecord] = [:]
    /// While it stays the same: from when the last sprint started or ended until the next one does.
    let validity: Range<Date>
    /// What it was worked out from.
    private let plans: [SprintPlan.ID: SprintPlan]
    private let results: [Sprint.ID: SprintResult]

    init(_ state: TrackerState, now: Date) {
        (plans, results) = (state.sprintPlans, state.sprintResults)
        timelines = Dictionary(uniqueKeysWithValues: state.sprintPlans.values.map {
            ($0.projectID, SprintTimeline($0, now: now))
        })
        for (project, timeline) in timelines {
            for (index, entry) in timeline.entries.enumerated() { places[entry.sprint.id] = (project, index) }
        }
        let turns = timelines.values.flatMap { $0.entries.flatMap { [$0.startsAt, $0.endsAt] } }
        validity = (turns.filter { $0 <= now }.max() ?? .distantPast)
            ..< (turns.filter { $0 > now }.min() ?? .distantFuture)
        for (id, result) in results { records[id] = SprintRecord(result, of: entry(id)?.sprint) }
    }

    /// Whether the sprints of `state` at `now` are these. Quick when nothing was written to its plans and results.
    func isSame(for state: TrackerState, at now: Date) -> Bool {
        validity.contains(now) && plans == state.sprintPlans && results == state.sprintResults
    }

    func entry(_ id: Sprint.ID) -> SprintTimeline.Entry? {
        places[id].flatMap { timelines[$0.project]?.entries[$0.index] }
    }

    /// What is recorded of the end of the sprint.
    func record(of id: Sprint.ID) -> SprintRecord? { records[id] }

    /// What became of the Task at the end of the sprint; nil when nothing is recorded.
    private func outcome(of task: Task, in sprint: Sprint) -> SprintOutcome? {
        guard let known = records[sprint.id]?.outcomes[task.id] else { return nil }
        return known ?? .rolledOver
    }

    /// The sprint to show for `task`: the one it was put in, or where the rollovers took it from there. nil when it is
    /// in none or its Project does not use sprints.
    func sprint(of task: Task) -> Sprint? {
        guard let project = task.projectID, timelines[project]?.isOn == true else { return nil }
        return entry(of: task)?.sprint
    }

    /// The same, also while the Project does not use sprints. A sprint counts only in its own Project.
    func entry(of task: Task) -> SprintTimeline.Entry? {
        guard let id = task.sprintID, let place = places[id], place.project == task.projectID,
              let entries = timelines[place.project]?.entries else { return nil }
        for entry in entries[place.index...] {
            guard entry.sprint.phase == .past, let outcome = outcome(of: task, in: entry.sprint) else { return entry }
            switch outcome {
            case .completed, .canceled: return entry
            case .left: return nil
            case .rolledOver: continue
            }
        }
        return nil
    }

    /// How the Task can be planned in sprints; nil when it cannot.
    func settings(for task: Task) -> SprintSettings? {
        task.projectID.flatMap { timelines[$0] }.flatMap { $0.isOn ? $0.settings : nil }
    }

    /// The current and the upcoming sprints that Tasks of the Project can be planned for; none while it does not use
    /// sprints.
    func plannable(in project: Project.ID) -> [Sprint] {
        guard let timeline = timelines[project], timeline.isOn else { return [] }
        return timeline.shown(with: []).filter { $0.phase != .past }
    }

    /// The sprints that Tasks are in now.
    func used(by tasks: some Sequence<Task>) -> Set<Sprint.ID> {
        timelines.isEmpty ? [] : Set(tasks.lazy.compactMap { sprint(of: $0)?.id })
    }

    /// When the next sprint ends; nil when no Project uses sprints.
    func nextEnd(after now: Date) -> Date? {
        timelines.values.lazy.filter(\.isOn).flatMap(\.entries).map(\.endsAt).filter { $0 > now }.min()
    }

    /// The name of the sprint that `task` was in at `time`, for the timeline of the Task: the same as `entry(of:)`, but
    /// only sprints that were over by then took it to another one.
    func name(of task: Task, at time: Date) -> String? {
        guard let id = task.sprintID else { return nil }
        guard let place = places[id], let entries = timelines[place.project]?.entries else { return "another sprint" }
        for entry in entries[place.index...] {
            guard entry.endsAt <= time, let outcome = outcome(of: task, in: entry.sprint) else {
                return entry.sprint.name
            }
            switch outcome {
            case .completed, .canceled: return entry.sprint.name
            case .left: return nil
            case .rolledOver: continue
            }
        }
        return nil
    }

    /// The sprint that this earlier version of a Task was in at `time`: the same as `entry(of:)`, but only sprints that
    /// were over by then took it to another one, and one in which this version was not finished yet, or was, counts as
    /// it did then. (Undo can change the result of a sprint that is over.)
    func sprintID(of task: Task, at time: Date) -> Sprint.ID? {
        guard let id = task.sprintID, let place = places[id], place.project == task.projectID,
              let entries = timelines[place.project]?.entries else { return nil }
        for entry in entries[place.index...] {
            guard entry.endsAt <= time, let outcome = outcome(of: task, in: entry.sprint) else {
                return entry.sprint.id
            }
            let wasClosed = outcome == .completed || outcome == .canceled
            if let closedAt = task.closedAt, wasClosed || closedAt < entry.countsUntil { return entry.sprint.id }
            if outcome == .left { return nil }
        }
        return nil
    }

    /// `task` with the sprint to show, for results.
    func withVisibleSprint(_ task: Task) -> Task {
        guard task.sprintID != nil else { return task }
        let visible = sprint(of: task)?.id
        guard visible != task.sprintID else { return task }
        var task = task
        task.sprintID = visible
        return task
    }
}
