import Foundation
import OrganaiserCore
import Testing

/// Sprints that end on two devices, each with changes the other does not know yet. Every test runs with either device
/// sending first.
struct SprintSyncTests {
    /// Two devices with Sprint 1 of ORG and an open Task in it.
    private func devices(in timeZone: TimeZone? = nil) async throws -> (SprintBed, SprintBed) {
        let first = try await SprintBed.weekly()
        try await first.run(CreateProject(name: "Other", key: "OTH"))
        try await first.task("Open", sprint: "current")
        return (first, try await first.otherDevice(in: timeZone))
    }

    private func meet(_ one: SprintBed, _ other: SprintBed, _ isInOrder: Bool) async throws {
        if isInOrder { try await SprintBed.meet(one, other) } else { try await SprintBed.meet(other, one) }
        func sprintRecords(_ bed: SprintBed) async throws -> Set<TrackerRecord> {
            Set(try await bed.store.load().filter {
                [.sprintPlan, .sprintResult, .task].contains($0.id.kind)
            })
        }
        #expect(try await sprintRecords(one) == sprintRecords(other))
        #expect(try await one.rollovers() == other.rollovers())
        let calls = try await one.rollovers().count
        for bed in [one, other] { try await bed.commands.rollOverSprints() }
        #expect(try await one.rollovers().count == calls)
        #expect(try await sprintRecords(one) == sprintRecords(other))
    }

    @Test(arguments: [true, false])
    func bothRollOverOffline(isInOrder: Bool) async throws {
        let (one, other) = try await devices()
        for (index, bed) in [one, other].enumerated() {
            bed.clock.now = day(7, hour: 1 + index)
            try await bed.commands.rollOverSprints()
            #expect(try await bed.rollovers().count == 1)
        }

        try await meet(one, other, isInOrder)

        for bed in [one, other] {
            #expect(try await bed.rollovers().count == 1)
            #expect(try await bed.sprint(of: "ORG-1") == 2)
        }
    }

    @Test(arguments: [true, false])
    func oneDeviceWasClosedForSeveralSprints(isInOrder: Bool) async throws {
        let (one, closed) = try await devices()
        for week in 1...3 {
            one.clock.now = day(7 * week)
            try await one.commands.rollOverSprints()
        }
        try await one.move("ORG-1", to: .completed)
        closed.clock.now = day(29)
        try await closed.commands.rollOverSprints()
        #expect(try await closed.sprint(of: "ORG-1") == 5)
        one.clock.now = day(29)

        try await meet(one, closed, isInOrder)

        for bed in [one, closed] {
            #expect(try await bed.sprint(of: "ORG-1") == 4)
            #expect(try await bed.numbers(3) == SprintNumbers(scope: 1, started: 0, completed: 0))
            #expect(try await bed.numbers(4) == SprintNumbers(scope: 1, started: 0, completed: 1))
            #expect(try await bed.rollovers().count == 4)
        }
    }

    @Test(arguments: [true, false])
    func theSettingsChangeWhileTheOtherDeviceRollsOver(isInOrder: Bool) async throws {
        let (one, other) = try await devices()
        one.clock.now = day(5)
        try await one.run(SetUpSprints(projectKey: "ORG", weeks: 2))
        // With what the other device knows, Sprint 2 is over too.
        other.clock.now = day(15)
        try await other.commands.rollOverSprints()
        #expect(try await other.sprint(of: "ORG-1") == 3)
        one.clock.now = day(15)

        try await meet(one, other, isInOrder)

        for bed in [one, other] {
            #expect(try await bed.outline()[1] == "2 current 2026-12-21 – 2027-01-03")
            #expect(try await bed.sprint(of: "ORG-1") == 2)
            #expect(try await bed.result(1)?.tasks.map(\.outcome.known) == [.rolledOver])
        }

        try await one.move("ORG-1", to: .completed)
        one.clock.now = day(21)
        other.clock.now = day(21)
        for bed in [one, other] { try await bed.commands.rollOverSprints() }
        try await meet(one, other, isInOrder)
        for bed in [one, other] {
            #expect(try await bed.sprint(of: "ORG-1") == 2)
            #expect(try await bed.numbers(2)?.completed == 1)
            #expect(try await bed.rollovers().count == 2)
        }
    }

    @Test(arguments: [true, false])
    func sprintsAreSwitchedOffWhileTheOtherDeviceRollsOver(isInOrder: Bool) async throws {
        let (one, other) = try await devices()
        one.clock.now = day(3)
        try await one.run(SetUpSprints(projectKey: "ORG", isOn: false))
        for bed in [one, other] {
            bed.clock.now = day(8)
            try await bed.commands.rollOverSprints()
        }
        try await meet(one, other, isInOrder)
        for bed in [one, other] {
            #expect(try await bed.sprint(of: "ORG-1") == nil)
            #expect(try await bed.rollovers().count == 1)
        }
        try await one.run(SetUpSprints(projectKey: "ORG", isOn: true))
        try await meet(one, other, isInOrder)
        #expect(try await other.sprint(of: "ORG-1") == 2)
    }

    @Test(arguments: [true, false])
    func aTaskFinishedInTimeOnTheOtherDeviceCountsForTheSprint(isInOrder: Bool) async throws {
        let (one, other) = try await devices()
        try await one.run(UpdateTasks([TaskUpdate(task: "ORG-1", title: "New name")]))
        one.clock.now = day(6)
        try await one.move("ORG-1", to: .completed)
        other.clock.now = day(7)
        try await other.commands.rollOverSprints()
        #expect(try await other.sprint(of: "ORG-1") == 2)
        one.clock.now = day(7)

        try await meet(one, other, isInOrder)

        for bed in [one, other] {
            #expect(try await bed.sprint(of: "ORG-1") == 1)
            #expect(try await bed.numbers(1) == SprintNumbers(scope: 1, started: 0, completed: 1))
            #expect(try await bed.commands.execute(GetTask(task: "ORG-1"), as: .user).task.title == "New name")
            #expect(try await bed.rollovers().map(\.summary) == ["Ended Sprint 1 of Project ORG: 1 Task completed"])
        }
    }

    @Test(arguments: [true, false])
    func aTaskFinishedAfterTheEndCountsForTheNextSprint(isInOrder: Bool) async throws {
        let (one, other) = try await devices()
        other.clock.now = day(7)
        try await other.commands.rollOverSprints()
        one.clock.now = day(8)
        try await one.move("ORG-1", to: .completed)
        other.clock.now = day(8)

        try await meet(one, other, isInOrder)

        for bed in [one, other] {
            #expect(try await bed.sprint(of: "ORG-1") == 2)
            #expect(try await bed.numbers(1)?.completed == 0)
        }
    }

    @Test(arguments: [true, false])
    func aTaskGetsAnotherSprintOrProjectWhileTheOtherDeviceRollsOver(isInOrder: Bool) async throws {
        let (one, other) = try await devices()
        try await one.task("Second", sprint: "current")
        try await one.task("Third", sprint: "current")
        try await meet(one, other, isInOrder)
        one.clock.now = day(5)
        try await one.update("ORG-1", TaskFields(sprint: "Sprint 3"))
        try await one.run(MoveTaskToProject(task: "ORG-2", projectKey: "OTH"))
        try await one.update("ORG-3", TaskFields(), clear: [.sprint])
        other.clock.now = day(7)
        try await other.commands.rollOverSprints()
        one.clock.now = day(7)

        try await meet(one, other, isInOrder)

        for bed in [one, other] {
            #expect(try await bed.sprint(of: "ORG-1") == 3)
            #expect(try await bed.sprint(of: "OTH-1") == nil)
            #expect(try await bed.sprint(of: "ORG-3") == nil)
        }
    }

    @Test(arguments: [true, false])
    func clocksAndTimeZonesDiffer(isInOrder: Bool) async throws {
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let (one, other) = try await devices(in: tokyo)
        // Monday in Tokyo, and still Sunday where the sprints were set up.
        other.clock.now = day(6, hour: 20)
        try await other.commands.rollOverSprints()
        #expect(try await other.rollovers().isEmpty)
        // A clock that is two hours fast ends the sprint early.
        other.clock.now = day(7, hour: 1)
        try await other.commands.rollOverSprints()
        one.clock.now = day(6, hour: 23)
        #expect(try await one.sprint(of: "ORG-1") == 1)
        try await one.move("ORG-1", to: .completed)

        // The sprint goes on for the first device, which leaves the early result alone.
        try await SprintBed.meet(isInOrder ? one : other, isInOrder ? other : one)
        #expect(try await one.sprint(of: "ORG-1") == 1)
        one.clock.now = day(7, hour: 2)
        try await meet(one, other, isInOrder)

        for bed in [one, other] {
            #expect(try await bed.sprint(of: "ORG-1") == 1)
            #expect(try await bed.numbers(1)?.completed == 1)
            #expect(try await bed.rollovers().count == 1)
        }
    }

    @Test func bothSwitchSprintsOnAndGetOnePlan() async throws {
        let one = SprintBed()
        try await one.run(CreateProject(name: "Organaiser", key: "ORG"))
        let other = try await one.otherDevice()
        for bed in [one, other] {
            try await bed.run(SetUpSprints(projectKey: "ORG", isOn: true, weeks: 1, startDay: .monday))
            try await bed.task("Task", sprint: "current")
        }
        try await SprintBed.meet(one, other)
        let numbers = try await [one.numbers(1), other.numbers(1)]
        #expect(numbers == Array(repeating: SprintNumbers(scope: 2, started: 0, completed: 0), count: 2))
    }

    @Test func theAppRollsOverAtLaunchAndWhenTheDataChanges() async throws {
        let bed = try await SprintBed.weekly()
        try await bed.task("Open", sprint: "current")
        bed.clock.now = day(7)
        let schedule = SprintRolloverSchedule(commands: bed.commands, clock: bed.clock)
        let running = _Concurrency.Task { await schedule.run() }
        defer { running.cancel() }
        func waitForRollovers(_ count: Int) async throws {
            for _ in 0..<500 where try await bed.rollovers().count < count {
                try await _Concurrency.Task.sleep(for: .milliseconds(10))
            }
            #expect(try await bed.rollovers().count == count)
        }
        try await waitForRollovers(1)
        bed.clock.now = day(14)
        _ = try await bed.commands.execute(CreateProject(name: "Any", key: "ANY"), as: .user)
        try await waitForRollovers(2)
    }
}
