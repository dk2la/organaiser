import Foundation
import OrganaiserCore
import Testing

/// What happens when a sprint ends. The sprints are one week from Monday, 14 December 2026 (`SprintBed.weekly`).
struct SprintRolloverTests {
    @Test func openTasksGoOnToTheNextSprintAndThoseInBacklogLeave() async throws {
        let bed = try await SprintBed.weekly()
        try await bed.task("Open", sprint: "current")
        try await bed.task("Started", sprint: "Sprint 1", .started)
        try await bed.task("Later", sprint: "1", .backlog)
        try await bed.task("Done", sprint: "current", .completed)
        try await bed.task("Dropped", sprint: "current", .canceled)

        bed.clock.now = day(7)
        let next = try await bed.commands.rollOverSprints()

        #expect(next == day(14))
        #expect(try await [1, 2, 3, 4, 5].asyncMap { try await bed.sprint(of: "ORG-\($0)") } == [2, 2, nil, 1, 1])
        let entry = try #require(try await bed.rollovers().first)
        #expect(entry.actor == .automatic(rule: .sprintRollover))
        #expect(entry.summary == "Ended Sprint 1 of Project ORG: 1 Task completed, 1 canceled, 2 moved to Sprint 2, "
            + "1 left it for Backlog")
        #expect(try await bed.rollovers().count == 1)
        #expect(try await bed.commands.rollOverSprints() == day(14))
        #expect(try await bed.rollovers().count == 1)
    }

    @Test func aSprintNeverChangesTheDatesOfATask() async throws {
        let bed = try await SprintBed.weekly()
        try await bed.task("Open", sprint: "current")
        let before = try await bed.update("ORG-1", TaskFields(
            deadline: Day(year: 2026, month: 12, day: 18), plannedDate: Day(year: 2026, month: 12, day: 17)))
        bed.clock.now = day(8)
        try await bed.commands.rollOverSprints()
        let after = try await bed.commands.execute(GetTask(task: "ORG-1"), as: .user).task
        #expect(after.deadline == before.deadline)
        #expect(after.plannedDate == before.plannedDate)
    }

    @Test func severalSprintsEndWhileTheAppIsClosed() async throws {
        let bed = try await SprintBed.weekly()
        try await bed.task("Open", sprint: "current")
        try await bed.task("Planned ahead", sprint: "Sprint 3")

        bed.clock.now = day(29)
        // It shows right at once, whether or not the app recorded the ends already.
        #expect(try await bed.sprint(of: "ORG-1") == 5)
        #expect(try await bed.rollovers().isEmpty)
        try await bed.commands.rollOverSprints()

        #expect(try await bed.sprint(of: "ORG-2") == 5)
        #expect(try await bed.rollovers().count == 4)
        #expect(try await bed.result(1)?.tasks.count == 1)
        #expect(try await bed.result(3)?.tasks.count == 2)
    }

    @Test func aSprintWithoutTasksLeavesNoTrace() async throws {
        let bed = try await SprintBed.weekly()
        bed.clock.now = day(8)
        try await bed.commands.rollOverSprints()
        #expect(try await bed.rollovers().isEmpty)
        #expect(try await bed.result(1) == nil)
    }

    @Test func aPastSprintKeepsWhatItHadWhateverHappensToItsTasksLater() async throws {
        let bed = try await SprintBed.weekly()
        try await bed.run(SetProjectSettings(projectKey: "ORG", usesEstimates: true))
        try await bed.task("Done", sprint: "current", .completed, estimate: 5)
        try await bed.task("Started", sprint: "current", .started, estimate: 3)
        try await bed.task("Open", sprint: "current", estimate: 2)
        try await bed.task("Dropped", sprint: "current", .canceled, estimate: 8)
        let numbers = SprintNumbers(scope: 10, started: 3, completed: 5, isInPoints: true)
        #expect(try await bed.numbers(1) == numbers)

        bed.clock.now = day(7)
        try await bed.commands.rollOverSprints()
        #expect(try await bed.numbers(1) == numbers)
        #expect(try await bed.numbers(2) == SprintNumbers(scope: 5, started: 3, completed: 0, isInPoints: true))

        try await bed.move("ORG-1", to: .started)
        try await bed.move("ORG-2", to: .completed)
        try await bed.update("ORG-3", TaskFields(estimate: 13), clear: [.sprint])
        try await bed.run(DeleteTask(task: "ORG-4"))
        try await bed.run(EmptyTrash())
        try await bed.run(SetProjectSettings(projectKey: "ORG", usesEstimates: false))
        try await bed.commands.rollOverSprints()
        #expect(try await bed.numbers(1) == numbers)
        #expect(try await bed.sprint(of: "ORG-1") == 2)
        #expect(try await bed.numbers(2) == SprintNumbers(scope: 2, started: 1, completed: 1))
    }

    @Test func aTaskFinishedInTheCooldownCountsForTheSprintBefore() async throws {
        let bed = try await SprintBed.weekly(SetUpSprints(
            projectKey: "ORG", isOn: true, weeks: 1, startDay: .monday, cooldownWeeks: 1, addsStarted: true,
            addsCompleted: true))
        try await bed.task("Open", sprint: "current")
        try await bed.task("Other")
        try await bed.task("Third")
        bed.clock.now = day(8)
        try await bed.commands.rollOverSprints()
        #expect(try await bed.sprint(of: "ORG-1") == 2)

        try await bed.move("ORG-1", to: .completed)
        try await bed.move("ORG-2", to: .completed)
        try await bed.move("ORG-3", to: .started)
        try await bed.commands.rollOverSprints()

        #expect(try await [1, 2, 3].asyncMap { try await bed.sprint(of: "ORG-\($0)") } == [1, 1, 2])
        #expect(try await bed.numbers(1) == SprintNumbers(scope: 2, started: 0, completed: 2))
        // Still one entry, which tells what is known now.
        #expect(try await bed.rollovers().map(\.summary) == ["Ended Sprint 1 of Project ORG: 2 Tasks completed"])

        bed.clock.now = day(14)
        try await bed.task("Fourth", .completed)
        #expect(try await bed.sprint(of: "ORG-4") == 2)
    }

    @Test func switchedOffSprintsHideAndGoOnWithTheirTasks() async throws {
        let bed = try await SprintBed.weekly()
        try await bed.task("Open", sprint: "current")
        try await bed.task("Done", sprint: "current", .completed)
        try await bed.task("Planned ahead", sprint: "next")
        bed.clock.now = day(3)
        let off = try await bed.run(SetUpSprints(projectKey: "ORG", isOn: false))
        #expect(off.sprints.map(\.numbers) == [SprintNumbers(scope: 2, started: 0, completed: 1)])
        try await bed.commands.rollOverSprints()
        #expect(try await bed.sprint(of: "ORG-1") == nil)
        #expect(try await bed.commands.execute(GetTask(task: "ORG-1"), as: .user).task.sprintID == nil)
        #expect(await bed.message { try await bed.update("ORG-1", TaskFields(sprint: "current")) }?
            .contains("does not use sprints") == true)
        // Opened again meanwhile: the sprint that is over keeps it as completed.
        try await bed.move("ORG-2", to: .unstarted)

        bed.clock.now = day(20)
        try await bed.run(SetUpSprints(projectKey: "ORG", isOn: true))
        #expect(try await bed.outline()[1] == "2 upcoming 2027-01-04 – 2027-01-10")
        #expect(try await [1, 2, 3].asyncMap { try await bed.sprint(of: "ORG-\($0)") } == [2, 2, 2])
        #expect(try await bed.numbers(1) == SprintNumbers(scope: 2, started: 0, completed: 1))
    }

    // MARK: Undo

    @Test func undoNeverTouchesTheEndOfASprint() async throws {
        let bed = try await SprintBed.weekly()
        try await bed.task("Open", sprint: "current")
        try await bed.update("ORG-1", TaskFields(priority: .high))
        bed.clock.now = day(7)
        try await bed.commands.rollOverSprints()
        let entry = try #require(try await bed.rollovers().first)
        #expect(await bed.message { try await bed.run(UndoChange(entryID: entry.id)) }?
            .contains("The end of a sprint cannot be undone") == true)

        // A change from before the end can still be undone, and the Task stays in its new sprint.
        try await bed.undo()
        #expect(try await bed.commands.execute(GetTask(task: "ORG-1"), as: .user).task.priority == nil)
        #expect(try await bed.sprint(of: "ORG-1") == 2)
        #expect(try await bed.rollovers().count == 1)
    }

    @Test func undoingSwitchingOffGoesOnWithTheSprint() async throws {
        let bed = try await SprintBed.weekly()
        try await bed.task("Open", sprint: "current")
        bed.clock.now = day(2)
        try await bed.run(SetUpSprints(projectKey: "ORG", isOn: false))
        try await bed.commands.rollOverSprints()
        try await bed.undo()
        #expect(try await bed.sprint(of: "ORG-1") == 1)
        try await bed.move("ORG-1", to: .completed)

        bed.clock.now = day(7)
        try await bed.commands.rollOverSprints()
        #expect(try await bed.numbers(1) == SprintNumbers(scope: 1, started: 0, completed: 1))
        #expect(try await bed.rollovers().map(\.summary) == ["Ended Sprint 1 of Project ORG: 1 Task completed"])
    }

    // MARK: Timeline

    @Test func theTimelineOfATaskTellsItsSprints() async throws {
        let bed = try await SprintBed.weekly()
        try await bed.task("Open", sprint: "current")
        try await bed.update("ORG-1", TaskFields(sprint: "next"))
        try await bed.update("ORG-1", TaskFields(sprint: "current"))
        bed.clock.now = day(7)
        try await bed.commands.rollOverSprints()
        try await bed.update("ORG-1", TaskFields(sprint: "next"))
        try await bed.update("ORG-1", TaskFields(), clear: [.sprint])
        let items = try await bed.commands.execute(GetTask(task: "ORG-1"), as: .user).timeline.items
        #expect(items.map(\.text) == [
            "Created the Task", "Changed the sprint from Sprint 1 to Sprint 2",
            "Changed the sprint from Sprint 2 to Sprint 1", "Moved from Sprint 1 to Sprint 2",
            "Changed the sprint from Sprint 2 to Sprint 3", "Removed the sprint (Sprint 3)"
        ])
        #expect(items[3].actor == .automatic(rule: .sprintRollover))
    }

    // MARK: When

    @Test func nothingIsRecordedBeforeTheFirstFetchIsComplete() async throws {
        let source = try await SprintBed.weekly()
        try await source.task("Open", sprint: "current")
        let device = SprintBed(day(8), store: InMemoryTrackerStore(isSyncing: true))
        _ = try await device.commands.execute(ListProjects(), as: .user)
        let records = try await source.store.load()

        try await device.receive(records.filter { $0.id.kind != .activityEntry }, isComplete: false)
        try await device.commands.rollOverSprints()
        try await device.run(CreateProject(name: "Other", key: "OTH"))
        #expect(try await device.sprint(of: "ORG-1") == 2)
        #expect(try await device.result(1) == nil)

        // The end of the fetch brings no more records, and still tells the app.
        try await device.receive([], isComplete: true)
        try await device.commands.rollOverSprints()
        #expect(try await device.result(1) != nil)
        #expect(try await device.rollovers().count == 1)
    }

    @Test func aFailedSaveIsTriedAgain() async throws {
        let bed = try await SprintBed.weekly()
        try await bed.task("Open", sprint: "current")
        bed.clock.now = day(7)
        await bed.store.failNextApply(with: CocoaError(.fileWriteOutOfSpace))
        #expect(await bed.message { try await bed.commands.rollOverSprints() } != nil)
        #expect(try await bed.result(1) == nil)
        try await bed.commands.rollOverSprints()
        #expect(try await bed.rollovers().count == 1)
    }
}
