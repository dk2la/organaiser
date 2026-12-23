import Foundation
@testable import OrganaiserCore
import Testing

/// The graph of a sprint. The sprints are one week from Monday, 14 December 2026 (`SprintBed.weekly`).
struct SprintReportTests {
    // MARK: The current sprint

    @Test func theGraphFollowsWhatHappensToTheTasks() async throws {
        let bed = try await SprintBed.weekly()
        try await bed.task("Build", sprint: "current")
        try await bed.task("Test", sprint: "current")
        try await bed.task("Later")
        #expect(try await bed.graph() == ["start 0/0/0", "14 2/0/0"])

        bed.clock.now = day(1, hour: 9)
        try await bed.move("ORG-1", to: .started)
        try await bed.update("ORG-3", TaskFields(sprint: "current"))
        bed.clock.now = day(2, hour: 9)
        try await bed.move("ORG-1", to: .completed)
        try await bed.move("ORG-2", to: .canceled)
        bed.clock.now = day(3, hour: 9)
        try await bed.move("ORG-1", to: .started)  // Reopened.
        try await bed.update("ORG-3", TaskFields(), clear: [.sprint])

        #expect(try await bed.graph() == ["start 0/0/0", "14 2/0/0", "15 3/1/0", "16 2/0/1", "17 1/1/0"])
        let report = try await bed.report()
        #expect(report.numbers == SprintNumbers(scope: 1, started: 1, completed: 0))
        #expect(report.days.map(\.day.day) == [14, 15, 16, 17, 18, 19, 20])
    }

    @Test func itCountsEstimatesWhereTheProjectUsesThem() async throws {
        let bed = try await SprintBed.weekly()
        try await bed.run(SetProjectSettings(projectKey: "ORG", usesEstimates: true))
        try await bed.task("Build", sprint: "current", estimate: 2)
        try await bed.task("Test", sprint: "current")
        bed.clock.now = day(1, hour: 9)
        try await bed.update("ORG-1", TaskFields(estimate: 8))
        bed.clock.now = day(2, hour: 9)
        try await bed.move("ORG-1", to: .completed)
        #expect(try await bed.graph() == ["start 0/0/0", "14 3/0/0", "15 9/0/0", "16 9/0/8"])
        #expect(try await bed.report().isInPoints)

        // One unit for the whole graph.
        try await bed.run(SetProjectSettings(projectKey: "ORG", usesEstimates: false))
        #expect(try await bed.graph() == ["start 0/0/0", "14 2/0/0", "15 2/0/0", "16 2/0/1"])
        #expect(try await !bed.report().isInPoints)
    }

    @Test func tasksThatCameFromTheSprintBeforeAreThereFromTheStart() async throws {
        let bed = try await SprintBed.weekly()
        try await bed.task("Open", sprint: "current")
        try await bed.task("Done", sprint: "current", .completed)
        try await bed.task("Planned", sprint: "next", .started)
        bed.clock.now = day(8, hour: 9)
        try await bed.move("ORG-1", to: .completed)
        #expect(try await bed.graph() == ["start 2/1/0", "21 2/1/0", "22 2/1/1"])
    }

    @Test func movedDeletedAndRestoredTasksLeaveAndComeBack() async throws {
        let bed = try await SprintBed.weekly()
        try await bed.run(CreateProject(name: "Home", key: "HOME"))
        for title in ["Stays", "Moves", "Goes to Trash", "Gone for good"] {
            try await bed.task(title, sprint: "current")
        }
        bed.clock.now = day(1, hour: 9)
        try await bed.run(MoveTaskToProject(task: "ORG-2", projectKey: "HOME"))
        try await bed.run(DeleteTask(task: "ORG-3"))
        bed.clock.now = day(2, hour: 9)
        try await bed.undo()
        try await bed.run(DeleteTask(task: "ORG-4"))
        try await bed.run(EmptyTrash())
        #expect(try await bed.graph() == ["start 0/0/0", "14 4/0/0", "15 2/0/0", "16 2/0/0"])
    }

    @Test func aStatusThatChangedItsMeaningCountsAsItWas() async throws {
        let bed = try await SprintBed.weekly()
        let status = try await bed.run(CreateStatus(name: "Review", category: .started, projectKey: "ORG"))
        try await bed.task("Build", sprint: "current")
        try await bed.run(MoveTask(task: "ORG-1", statusID: status.id))
        bed.clock.now = day(1, hour: 9)
        try await bed.run(SetStatusCategory(statusID: status.id, category: .unstarted))
        #expect(try await bed.graph() == ["start 0/0/0", "14 1/1/0", "15 1/0/0"])
    }

    // MARK: The target

    @Test func theTargetLineIsFlatOnWeekends() async throws {
        let bed = try await SprintBed.weekly()
        for number in 1...4 { try await bed.task("Task \(number)", sprint: "current") }
        #expect(try await bed.report().days.map(\.target) == [0.8, 1.6, 2.4, 3.2, 4, 4, 4])
    }

    @Test func daysFollowTheTimeZoneOfThePlan() async throws {
        let bed = try await SprintBed.weekly()
        // 23:30 in Moscow on Tuesday, still Tuesday afternoon in New York.
        bed.clock.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        bed.clock.now = day(1, hour: 23).addingTimeInterval(1_800)
        try await bed.task("Late", sprint: "current")
        bed.clock.now = day(2, hour: 1)
        try await bed.task("After midnight", sprint: "current")
        #expect(try await bed.graph() == ["start 0/0/0", "14 0/0/0", "15 1/0/0", "16 2/0/0"])
    }

    // MARK: Past and upcoming sprints

    @Test func aPastSprintEndsWithItsResult() async throws {
        let bed = try await SprintBed.weekly(SetUpSprints(
            projectKey: "ORG", isOn: true, weeks: 1, startDay: .monday, cooldownWeeks: 1))
        for title in ["In time", "In the cooldown", "Open", "Backlog", "Dropped"] {
            try await bed.task(title, sprint: "current")
        }
        bed.clock.now = day(3, hour: 9)
        try await bed.move("ORG-1", to: .completed)
        try await bed.move("ORG-4", to: .backlog)
        try await bed.move("ORG-5", to: .canceled)
        bed.clock.now = day(8, hour: 9)
        try await bed.commands.rollOverSprints()
        try await bed.move("ORG-2", to: .completed)
        bed.clock.now = day(15, hour: 9)
        try await bed.commands.rollOverSprints()
        let expected = [
            "start 0/0/0", "14 5/0/0", "15 5/0/0", "16 5/0/0", "17 4/0/1", "18 4/0/1", "19 4/0/1", "20 4/0/2"
        ]
        #expect(try await bed.graph("Sprint 1") == expected)

        // What happens later changes nothing.
        try await bed.move("ORG-1", to: .started)
        try await bed.run(DeleteTask(task: "ORG-2"))
        try await bed.run(EmptyTrash())
        #expect(try await bed.graph("previous") == expected)
        let report = try await bed.report("1")
        #expect(report.outcome == SprintOutcomes(completed: 2, canceled: 1, rolledOver: 1, left: 1))
        #expect(report.numbers == SprintNumbers(scope: 4, started: 0, completed: 2))
        #expect(report.capacity == nil)
    }

    @Test func pastSprintsStayReadableWhileSprintsAreOff() async throws {
        let bed = try await SprintBed.weekly()
        try await bed.task("Done", sprint: "current", .completed)
        bed.clock.now = day(2, hour: 9)
        try await bed.run(SetUpSprints(projectKey: "ORG", isOn: false))
        #expect(try await bed.graph("previous") == ["start 0/0/0", "14 1/0/1", "15 1/0/1", "16 1/0/1"])
        #expect(await bed.message { _ = try await bed.report() }?.contains("no current sprint") == true)
    }

    @Test func anUpcomingSprintShowsTheCapacityOfTheLastThree() async throws {
        let bed = try await SprintBed.weekly()
        try await bed.task("Planned", sprint: "next")
        #expect(try await bed.report("next").capacity == nil)
        // Completes 4, 0 (with an open Task), nothing at all to do, 3 and 1.
        for (week, count) in [4, 0, 0, 3, 1].enumerated() {
            bed.clock.now = day(week * 7, hour: 9)
            if week == 1 { try await bed.task("Never done", sprint: "current") }
            if week == 2 { try await bed.run(DeleteTasks(["ORG-1", "ORG-6"])) }
            for number in 0..<count { try await bed.task("Done \(number)", sprint: "current", .completed) }
        }
        bed.clock.now = day(21, hour: 9)
        #expect(try await bed.report("next").capacity?.basis.map(\.completed) == [0, 4])

        bed.clock.now = day(35, hour: 9)
        let report = try await bed.report("next")
        #expect(report.days.isEmpty)
        #expect(report.start == nil)
        // (1 + 3 + 0) / 3; the week without Tasks says nothing.
        #expect(report.capacity == SprintCapacity(amount: 1, isInPoints: false, basis: [
            CompletedSprint(number: 5, completed: 1), CompletedSprint(number: 4, completed: 3),
            CompletedSprint(number: 2, completed: 0)
        ]))
        try await bed.run(SetProjectSettings(projectKey: "ORG", usesEstimates: true))
        #expect(try await bed.report("next").capacity == nil)  // Tasks say nothing about points.
    }

    @Test func aSprintWithoutTasksHasAnEmptyGraph() async throws {
        let bed = try await SprintBed.weekly()
        let report = try await bed.report()
        #expect(report.numbers == nil)
        #expect(try await bed.graph() == ["start 0/0/0", "14 0/0/0"])
        #expect(report.days.map(\.target).allSatisfy { $0 == 0 })
        try await bed.run(CreateProject(name: "Home", key: "HOME"))
        #expect(await bed.message { try await bed.run(GetSprint(projectKey: "HOME")) }?
            .contains("does not use sprints") == true)
    }

    // MARK: The log and the present disagree

    @Test func withoutTheLogTheDatesOfTheTasksTellWhatTheyCan() async throws {
        let source = try await SprintBed.weekly()
        try await source.task("Done", sprint: "current")
        bed(source, day: 1)
        try await source.task("Newer", sprint: "current", .started)
        bed(source, day: 2)
        try await source.move("ORG-1", to: .completed)
        bed(source, day: 3)
        let complete = try await source.graph()
        #expect(complete == ["start 0/0/0", "14 1/0/0", "15 2/1/0", "16 2/1/1", "17 2/1/1"])

        // Another device has the Tasks before the log.
        let device = SprintBed(source.clock.now)
        let records = try await source.store.load()
        _ = try await device.commands.execute(ListProjects(), as: .user)
        try await device.receive(records.filter { $0.id.kind != .activityEntry })
        #expect(try await device.graph() == complete)
        try await device.receive(records.filter { $0.id.kind == .activityEntry })
        #expect(try await device.graph() == complete)
    }

    @Test func aChangeThatSyncsLateGoesToItsDay() async throws {
        let mac = try await SprintBed.weekly()
        try await mac.task("Build", sprint: "current")
        try await mac.task("Test", sprint: "current")
        let phone = try await mac.otherDevice()
        phone.clock.now = day(1, hour: 9)
        try await phone.move("ORG-1", to: .completed)  // Offline.
        mac.clock.now = day(3, hour: 9)
        try await mac.move("ORG-2", to: .started)
        phone.clock.now = day(3, hour: 10)
        #expect(try await mac.graph() == ["start 0/0/0", "14 2/0/0", "15 2/0/0", "16 2/0/0", "17 2/1/0"])
        try await SprintBed.meet(phone, mac)
        for bed in [mac, phone] {
            #expect(try await bed.graph() == ["start 0/0/0", "14 2/0/0", "15 2/0/1", "16 2/0/1", "17 2/1/1"])
        }
    }

    // MARK: Everything together

    /// Whatever happens, each day in the graph shows what the list of sprints said at the end of that day; the last one
    /// what it says now, because undo can still change the result of a sprint that is over.
    @Test(arguments: 1...200) func everyDayShowsWhatTheListSaidThen(seed: Int) async throws {
        var random = SeededNumbers(seed: UInt64(seed))
        let bed = try await SprintBed.weekly()
        try await bed.run(CreateProject(name: "Home", key: "HOME"))
        try await bed.run(SetProjectSettings(projectKey: "ORG", usesEstimates: seed.isMultiple(of: 2)))
        for number in 1...8 { try await bed.task("Task \(number)", sprint: "current", estimate: nil) }
        var said: [Int: [SprintNumbers]] = [1: [], 2: []]
        for offset in 0..<14 {
            bed.clock.now = day(offset, hour: 11)
            for _ in 0..<6 { await change(in: bed, using: &random) }
            bed.clock.now = day(offset, hour: 23)
            let sprint = offset / 7 + 1
            let numbers = try await bed.numbers(sprint)
            said[sprint]?.append(numbers ?? SprintNumbers(scope: 0, started: 0, completed: 0, isInPoints: false))
            #expect(try await bed.report(String(sprint)).numbers == numbers)
        }
        for (sprint, days) in said {
            let last = try await bed.numbers(sprint) ?? SprintNumbers(scope: 0, started: 0, completed: 0)
            let expected = days.dropLast() + [last]
            let report = try await bed.report(String(sprint))
            // Without the unit: a day on which nothing had an amount is told in Tasks in the list.
            let shown = report.days.compactMap(\.numbers).map(Self.text).joined(separator: " ")
            #expect(shown == expected.map(Self.text).joined(separator: " "), "sprint \(sprint)")
        }
    }

    private func change(in bed: SprintBed, using random: inout SeededNumbers) async {
        let task = "ORG-\(Int.random(in: 1...9, using: &random))"
        let other = "ORG-\(Int.random(in: 1...9, using: &random))"
        let category = StatusCategory.allCases.randomElement(using: &random) ?? .started
        // A refused one, such as a change to a Task in Trash, is no change.
        switch Int.random(in: 0..<9, using: &random) {
        case 0, 1, 2: try? await bed.move(task, to: category)
        case 3: _ = try? await bed.update(task, TaskFields(sprint: "current"))
        case 4: _ = try? await bed.update(task, TaskFields(), clear: [.sprint])
        case 5: _ = try? await bed.run(DeleteTasks([task, other]))
        case 6: try? await bed.undo()
        case 7: _ = try? await bed.run(UpdateTasks([task, other].map {
            TaskUpdate(task: $0, fields: TaskFields(category: category, estimate: 4))
        }))
        default: _ = try? await bed.run(MoveTaskToProject(task: task, projectKey: Bool.random(using: &random)
            ? "HOME" : "ORG"))
        }
    }

    private static func text(_ numbers: SprintNumbers) -> String {
        "\(numbers.scope)/\(numbers.started)/\(numbers.completed)"
    }

    private func bed(_ bed: SprintBed, day offset: Int) { bed.clock.now = day(offset, hour: 9) }
}

/// The same numbers on every run.
private struct SeededNumbers: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed &* 0x9e37_79b9_7f4a_7c15 }

    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state ^ (state >> 29)
    }
}

extension SprintBed {
    func report(_ sprint: String? = nil) async throws -> SprintReport {
        try await commands.execute(GetSprint(projectKey: "ORG", sprint: sprint), as: .user)
    }

    /// The start and each day so far as "day scope/started/completed".
    func graph(_ sprint: String? = nil) async throws -> [String] {
        let report = try await report(sprint)
        let points = [("start", report.start)] + report.days.map { (String($0.day.day), $0.numbers) }
        return points.compactMap { name, numbers in
            numbers.map { "\(name) \($0.scope)/\($0.started)/\($0.completed)" }
        }
    }
}
