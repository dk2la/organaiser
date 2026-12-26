import Foundation
@testable import OrganaiserCore
import Testing

/// The rollover looks only at what changed since the last one. That has to give the same results as adding up every
/// sprint from all its Tasks (`slowRollover`), whatever happens in between.
struct RolloverChangesTests {
    private static let start = Date(timeIntervalSince1970: 1_797_206_400)  // Monday, 14 December 2026.
    private static let day = 86_400.0

    /// Three Projects with weekly sprints and Statuses of their own, and one without sprints.
    private struct Session {
        var state = TrackerState(records: [])
        var now = RolloverChangesTests.start
        var number = 0

        init() {
            for index in 0..<4 {
                let project = Project(id: UUID(), name: "P\(index)", key: "P\(index)", createdAt: now)
                state.projects[project.id] = project
                for (position, category) in StatusCategory.allCases.enumerated() {
                    let status = Status(
                        id: UUID(), name: category.rawValue, position: position, category: category,
                        projectID: project.id)
                    state.statuses[status.id] = status
                }
                guard index < 3 else { continue }
                var plan = SprintPlan(projectID: project.id, rhythms: [])
                plan.setRhythm(weeks: 1, startDay: .monday, cooldownWeeks: index == 2 ? 1 : 0, timeZone: .gmt, at: now)
                state.sprintPlans[plan.id] = plan
            }
            state.tasks.settle()
        }

        mutating func change() {
            switch Int.random(in: 0..<40) {
            case 0..<14: addTask()
            case 14..<30: changeTask()
            case 30..<34: changeResult()
            case 34: state.statuses.values.randomElement().map { state.statuses[$0.id]?.category = .completed }
            case 35: state.projects.values.randomElement().map {
                state.projects[$0.id]?.deletedAt = $0.isInTrash ? nil : now
            }
            case 36: switchSprints()
            default: now.addTimeInterval(.random(in: 0...6) * RolloverChangesTests.day)
            }
        }

        private func anySprint(of project: Project.ID?) -> Sprint.ID? {
            Bool.random() ? nil : project.map { Sprint.id(Int.random(in: 1...8), of: $0) }
        }

        private mutating func addTask() {
            number += 1
            let project = Int.random(in: 0..<8) == 0 ? nil : state.projects.keys.randomElement()
            let status = state.statuses.values.filter { $0.projectID == project }.randomElement() ?? .backlog
            var task = Task(
                id: UUID(), key: TaskKey(prefix: "T", number: number), title: "Task", statusID: status.id,
                createdAt: now)
            (task.projectID, task.sprintID) = (project, anySprint(of: project))
            state.tasks[task.id] = task
        }

        private mutating func changeTask() {
            guard let id = state.tasks.keys.randomElement(), var task = state.tasks[id] else { return }
            switch Int.random(in: 0..<6) {
            case 0: task.deletedAt = task.isInTrash ? nil : now
            case 1: task.sprintID = anySprint(of: task.projectID)
            case 2: task.projectID = state.projects.keys.randomElement()
            case 3:
                state.tasks[id] = nil
                return
            default:
                task.statusID = state.statuses.values.filter { $0.projectID == task.projectID }.randomElement()?.id
                    ?? UUID()
                let isClosed = state.status(of: task)?.category.isClosed ?? false
                let time = now.addingTimeInterval(.random(in: -9...0) * RolloverChangesTests.day)
                task.doneAt = isClosed ? time : nil
            }
            state.tasks[id] = task
        }

        /// As if another device, which knew more or less, had recorded it.
        private mutating func changeResult() {
            guard var result = state.sprintResults.values.randomElement() else { return }
            switch Int.random(in: 0..<7) {
            case 0: result.tasks.shuffle()
            case 1: result.tasks.removeAll()
            case 2: result.tasks = result.tasks.dropLast()
            case 3: result.endDay = result.endDay.adding(days: .random(in: -1...1))
            case 4: result.startDay = result.startDay.adding(days: 1)
            case 5:
                let outcomes = ["completed", "left", "rolledOver", "somethingNew"]
                for index in result.tasks.indices {
                    result.tasks[index].outcome = Choice(rawValue: outcomes.randomElement() ?? "")
                }
            default:
                state.sprintResults[result.id] = nil
                return
            }
            state.sprintResults[result.id] = result
        }

        private mutating func switchSprints() {
            guard var plan = state.sprintPlans.values.randomElement() else { return }
            if plan.isOn {
                plan.stop(at: now)
            } else {
                plan.setRhythm(weeks: 2, startDay: .monday, cooldownWeeks: 0, timeZone: .gmt, at: now)
            }
            state.sprintPlans[plan.id] = plan
        }
    }

    @Test(arguments: 0..<8) func itGivesTheSameAsLookingAtEverything(session number: Int) {
        var session = Session()
        var derived = DerivedData()
        var known: RolledOver?
        var recorded = 0
        for _ in 0..<250 {
            for _ in 0...Int.random(in: 0...2) { session.change() }
            if Bool.random() { session.state.tasks.settle() }
            let (state, now) = (session.state, session.now)
            var slow = state
            let results = slow.slowRollover(at: now)
            recorded += results.count

            var quick = state
            #expect(quick.rollOverSprints(at: now) == results)
            #expect(quick.sprintResults == slow.sprintResults)
            let after = state.rolledOver(at: now, since: known)
            #expect(after.state.sprintResults == slow.sprintResults)
            derived = DerivedData(after: derived)
            for time in [now, now.addingTimeInterval(0.001)] {
                let rolled = derived.rolledOver(state, at: time)
                #expect(rolled.state.sprintResults == slow.sprintResults)
                #expect((rolled.derived === derived) == results.isEmpty)
            }
            let fresh = SprintIndex(slow, now: now)
            let sprints = derived.rolledOver(state, at: now).derived.sprints(of: slow, at: now)
            for task in state.tasks.values {
                #expect(after.sprints.sprint(of: task) == fresh.sprint(of: task))
                #expect(sprints.sprint(of: task) == fresh.sprint(of: task))
            }
            // Like a device that may not always record what is over.
            if Int.random(in: 0..<3) > 0 {
                session.state = slow
                known = RolledOver(slow, after.sprints)
            }
        }
        // How many there are is up to chance; without any the session compared nothing.
        #expect(recorded > 0)
    }
}

extension TrackerState {
    /// The rollover as it was first written: every result is made again from all Tasks of the sprint.
    fileprivate mutating func slowRollover(at now: Date) -> [SprintResult] {
        guard !sprintPlans.isEmpty else { return [] }
        let index = SprintIndex(self, now: now)
        let chosen = Dictionary(grouping: tasks.values.filter { task in
            task.projectID != nil && task.sprintID.flatMap(index.entry)?.sprint.projectID == task.projectID
        }) { $0.sprintID }
        guard !chosen.isEmpty else { return [] }
        var changed: [SprintResult] = []
        for project in projects.values.filter({ !$0.isInTrash }).sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
            var arriving: [Task] = []
            for entry in index.timelines[project.id]?.entries ?? [] where entry.sprint.phase == .past {
                let members = (chosen[entry.sprint.id] ?? []) + arriving
                let time = now.addingTimeInterval(Double(changed.count) / 1000)
                let result = slowResult(of: entry, with: members, at: time)
                let goingOn = Set(result.tasks.filter { $0.outcome.known == .rolledOver }.map(\.id))
                arriving = members.filter { goingOn.contains($0.id) }
                guard result != sprintResults[result.id], !result.tasks.isEmpty else { continue }
                sprintResults[result.id] = result
                changed.append(result)
            }
        }
        return changed
    }

    private func slowResult(of entry: SprintTimeline.Entry, with members: [Task], at now: Date) -> SprintResult {
        let sprint = entry.sprint
        let old = sprintResults[sprint.id].flatMap { $0.endDay >= sprint.endDay ? $0 : nil }
        var tasks = Dictionary((old?.tasks ?? []).map { ($0.id, $0) }) { first, _ in first }
        for task in members where !task.isInTrash {
            guard let category = status(of: task)?.category else { continue }
            let recorded = tasks[task.id]
            let outcome = slowOutcome(of: task, in: category, at: entry, recorded: recorded?.outcome.known)
            if let recorded, recorded.outcome.known == outcome || recorded.outcome.known == nil { continue }
            tasks[task.id] = SprintTask(
                id: task.id, amount: recorded?.amount ?? amount(of: task), outcome: outcome,
                wasStarted: category == .started)
        }
        return SprintResult(
            number: sprint.number, projectID: sprint.projectID, startDay: sprint.startDay, endDay: sprint.endDay,
            recordedAt: old?.recordedAt ?? now,
            isInPoints: old?.isInPoints ?? (projects[sprint.projectID]?.estimateSettings != nil),
            tasks: tasks.values.sorted { $0.id.uuidString < $1.id.uuidString })
    }

    private func slowOutcome(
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
}
