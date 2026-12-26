import Foundation

/// What a sprint added up to on each of its days, worked out from the Activity log.
///
/// It goes back from what is known: a Task was at any moment as the first later log entry found it
/// (`RecordChange.before`). Without a later entry it was as it is now, or for a past sprint as its `SprintResult` says.
/// So whatever a command did, a bulk change, a move, a deletion or an undo, needs no rule of its own, and the last
/// point always is what the list of sprints says.
///
/// Where the log and the present disagree, because entries are missing or have not synced yet:
///
/// - The present, or the result, wins. The earlier days show the Task as it is until the log says otherwise, and
///   are right once the entries arrive.
/// - The Task's own dates correct that: it is not counted before it was created, and not as completed before it was
///   completed. In which Status it was until then nobody knows, so it does not count as started.
/// - What a past sprint had completed only in the cooldown after it, or was corrected later, shows on its last day.
///
/// The whole graph is in one unit, that of its last point, also for days on which the Project counted differently.
struct SprintHistory {
    /// What the sprint had when it started.
    let start: SprintNumbers
    private let known: [Day: SprintNumbers]
    private let sprint: Sprint
    private let scope: Int

    /// - Parameter numbers: what the sprint adds up to now, or did at its end.
    init(
        of entry: SprintTimeline.Entry, in state: TrackerState, index: SprintIndex, isInPoints: Bool,
        now numbers: SprintNumbers?, at now: Date
    ) {
        let last = numbers ?? SprintNumbers(scope: 0, started: 0, completed: 0, isInPoints: isInPoints)
        sprint = entry.sprint
        scope = last.scope
        let days = entry.sprint.days.filter { $0.start(in: entry.zone) <= now }
        // The start, and the end of each day but the last.
        let times = [entry.startsAt] + days.dropLast().map { $0.adding(days: 1).start(in: entry.zone) }
        let points = SprintReplay(of: entry, in: state, index: index, isInPoints: isInPoints).numbers(at: times)
        start = points.first ?? last
        known = Dictionary(uniqueKeysWithValues: zip(days, points.dropFirst() + [last]))
    }

    /// Every day of the sprint with the target line: from nothing at the start to the whole scope at the end, even over
    /// Monday to Friday and flat on weekends.
    func days() -> [SprintDay] {
        let days = sprint.days
        // One that was switched off can be as short as a weekend.
        let hasWorkingDay = days.contains { !$0.isWeekend }
        let working = days.map { !hasWorkingDay || !$0.isWeekend }
        let total = Double(working.count { $0 })
        var passed = 0.0
        return zip(days, working).map { day, isWorking in
            if isWorking { passed += 1 }
            let target = (Double(scope) * passed / total * 10).rounded() / 10
            return SprintDay(day: day, numbers: known[day], target: target)
        }
    }
}

extension Sprint {
    /// From the first to the last.
    var days: [Day] {
        var days = [startDay]
        while let last = days.last, last < endDay { days.append(last.adding(days: 1)) }
        return days
    }
}

extension Day {
    /// Saturday or Sunday.
    public var isWeekend: Bool { daysAfterMonday >= 5 }
}

/// The Tasks of a sprint at earlier moments (see `SprintHistory`).
private struct SprintReplay {
    private let entry: SprintTimeline.Entry
    private let state: TrackerState
    /// What a past sprint had at its end; nil for the current one.
    private let result: [Task.ID: SprintTask]?
    private let isInPoints: Bool
    private var tasks: [Task.ID: EarlierValues<SprintMember>] = [:]
    private var statuses: [Status.ID: EarlierValues<StatusCategory>] = [:]
    /// The Tasks that the sprint has now, as they are now.
    private var current: [Task.ID: SprintMember] = [:]

    init(of entry: SprintTimeline.Entry, in state: TrackerState, index: SprintIndex, isInPoints: Bool) {
        self.entry = entry
        self.state = state
        self.isInPoints = isInPoints
        let result = state.sprintResults[entry.sprint.id]
        let isPast = entry.sprint.phase == .past
        self.result = isPast
            ? Dictionary((result?.tasks ?? []).map { ($0.id, $0) }) { first, _ in first } : nil
        let countsUnestimated = !isInPoints
            || state.project(entry.sprint.projectID, at: isPast ? entry.endsAt : .distantFuture)?
                .countsUnestimated ?? true
        func member(_ task: Task) -> SprintMember? {
            SprintMember(
                task, of: entry, in: index, amount: isInPoints ? task.estimate ?? (countsUnestimated ? 1 : 0) : 1)
        }

        for logged in state.activityLog
        where logged.time > entry.startsAt && (logged.touches(.task) || logged.touches(.status)) {
            for change in logged.changes {
                switch change.before {
                case .task(let task):
                    tasks[task.id, default: EarlierValues()].add(member(task), before: logged.time)
                case .status(let status):
                    statuses[status.id, default: EarlierValues()].add(status.category, before: logged.time)
                case nil:
                    if case .task(let task) = change.after {
                        tasks[task.id, default: EarlierValues()].add(nil, before: logged.time)
                    }
                default: break
                }
            }
        }
        for id in tasks.keys { tasks[id]?.sort() }
        for id in statuses.keys { statuses[id]?.sort() }
        if !isPast { current = state.tasks.compactMapValues(member) }
    }

    /// - Parameter times: in their order, from the start of the sprint on.
    func numbers(at times: [Date]) -> [SprintNumbers] {
        var sums = times.map { _ in SprintNumbers(scope: 0, started: 0, completed: 0, isInPoints: isInPoints) }
        for id in Set(current.keys).union(result.map { Array($0.keys) } ?? []).union(tasks.keys) {
            let earlier = tasks[id]?.values ?? []
            var place = 0
            for version in earlier + [(until: .distantFuture, value: current[id])] where place < times.count {
                guard version.until > times[place] else { continue }
                let isLast = version.until == .distantFuture
                let known = version.value.map(knownCategory)
                while place < times.count, times[place] < version.until {
                    let found = isLast && result != nil
                        ? resultValue(of: id, at: times[place])
                        : version.value.flatMap { value(of: $0, known: known ?? nil, at: times[place]) }
                    if let (category, amount) = found, category != .canceled {
                        sums[place].scope += amount
                        if category == .started { sums[place].started += amount }
                        if category == .completed { sums[place].completed += amount }
                    }
                    place += 1
                }
            }
        }
        return sums
    }

    /// The category and the amount of a Task of a past sprint that has not changed since `time`.
    private func resultValue(of id: Task.ID, at time: Date) -> (StatusCategory, amount: Int)? {
        guard let task = result?[id] else { return nil }
        let now = state.tasks[id]
        guard now.map({ $0.createdAt <= time }) ?? true else { return nil }
        // Closed again after the sprint, it says nothing about when it was closed in it.
        let closedAt = now?.closedAt.flatMap { $0 < entry.countsUntil ? $0 : nil } ?? .distantPast
        let category = task.category
        return (category.isClosed && closedAt > time ? .unstarted : category, isInPoints ? task.amount : 1)
    }

    private func value(
        of member: SprintMember, known: StatusCategory?, at time: Date
    ) -> (StatusCategory, amount: Int)? {
        guard member.createdAt <= time, member.deletedAt.map({ $0 > time }) ?? true else { return nil }
        if let closedAt = member.closedAt, closedAt > time { return (.unstarted, member.amount) }
        return (known ?? statuses[member.statusID]?.value(at: time) ?? category(of: member), member.amount)
    }

    /// The category of the member's Status when that was the same all the time.
    private func knownCategory(of member: SprintMember) -> StatusCategory? {
        statuses[member.statusID] == nil ? category(of: member) : nil
    }

    /// Of a Status that is not here any more only the dates of the Task still tell something.
    private func category(of member: SprintMember) -> StatusCategory {
        state.statuses[member.statusID]?.category ?? member.categoryByDates
    }
}

/// What the graph needs to know about a Task that is in the sprint.
private struct SprintMember {
    let statusID: Status.ID
    let amount: Int
    let createdAt: Date
    let deletedAt: Date?
    let closedAt: Date?
    let categoryByDates: StatusCategory

    /// nil when this version of the Task is not in the sprint. That is the same all through the sprint: the ones that
    /// can have taken the Task there ended before it.
    init?(_ task: Task, of entry: SprintTimeline.Entry, in index: SprintIndex, amount: Int) {
        guard index.sprintID(of: task, at: entry.startsAt) == entry.sprint.id else { return nil }
        statusID = task.statusID
        self.amount = amount
        createdAt = task.createdAt
        deletedAt = task.deletedAt
        closedAt = task.closedAt
        categoryByDates = task.doneAt != nil ? .completed : task.canceledAt != nil ? .canceled : .unstarted
    }
}

/// The values that something had until each of its changes, earliest first.
private struct EarlierValues<Value> {
    private(set) var values: [(until: Date, value: Value?)] = []

    mutating func add(_ value: Value?, before time: Date) { values.append((time, value)) }

    /// Changes of the same moment stay in the order of the log.
    mutating func sort() {
        guard zip(values, values.dropFirst()).contains(where: { $0.until > $1.until }) else { return }
        values = values.enumerated().sorted { ($0.element.until, $0.offset) < ($1.element.until, $1.offset) }
            .map(\.element)
    }

    /// nil when it did not change after `time`, or did not exist then.
    func value(at time: Date) -> Value? { values.first { $0.until > time }?.value }
}

private extension TrackerState {
    /// The Project as it was at `time`.
    func project(_ id: Project.ID, at time: Date) -> Project? {
        var next: (time: Date, project: Project)?
        for entry in activityLog
        where entry.time > time && next.map({ entry.time < $0.time }) ?? true && entry.touches(.project, id) {
            for case .project(let project)? in entry.changes.lazy.map(\.before) where project.id == id {
                next = (entry.time, project)
            }
        }
        return next?.project ?? projects[id]
    }
}
