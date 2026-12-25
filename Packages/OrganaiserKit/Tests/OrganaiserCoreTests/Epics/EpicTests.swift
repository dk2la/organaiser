import Foundation
import OrganaiserCore
import Testing

/// Making, changing, ordering and deleting epics and their milestones.
struct EpicTests {
    @Test func anEpicIsCreatedWithItsMilestonesInOneStep() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)

        let created = try await commands.execute(
            CreateEpic(
                name: " Launch ", projectKey: "org", description: "Ship it", priority: .high, state: .planned,
                startDay: .december(20), targetDay: .december(31), milestones: [
                    NewMilestone(name: "Alpha", description: "For us", day: .december(24)), NewMilestone(name: "Beta")
                ]),
            as: .user)

        #expect(created.epic.name == "Launch")
        #expect(created.epic.description == "Ship it")
        #expect(created.epic.priority == .high)
        #expect(created.epic.state == .planned)
        #expect(created.epic.startDay == .december(20))
        #expect(created.epic.targetDay == .december(31))
        #expect(created.progress == nil)
        #expect(created.milestones.map(\.milestone.name) == ["Alpha", "Beta"])
        #expect(created.milestones[0].milestone.description == "For us")
        #expect(created.milestones[0].milestone.day == .december(24))
        #expect(try await commands.epicDetails("launch") == created)
        #expect(try await commands.execute(ListEpics(projectKey: "ORG"), as: .user) == [created])
        #expect(try await commands.lastEntry().summary == "Created Epic “Launch”")

        try await commands.undoLastEntry()
        #expect(try await commands.epicOutline().isEmpty)
    }

    @Test func anInvalidMilestoneIsNamedAndNothingIsCreated() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)

        let repeated = await message { try await commands.epic("Launch", milestones: ["Beta", "beta"]) }

        #expect(repeated == """
            milestones[1] (beta): There is already a milestone named “Beta” in the epic “Launch”. Nothing was changed.
            """)
        #expect(try await commands.epicOutline().isEmpty)
    }

    @Test func namesAreUniquePerProjectAndPerEpic() async throws {
        let commands = try await CommandLayer.withEpics()

        #expect(await message { try await commands.epic("LAUNCH") }
            == "There is already an epic named “Launch” in Project ORG.")
        #expect(await message { try await commands.epic(" ") } == "An epic needs a name.")
        try await commands.epic("Launch", in: "WORK")
        #expect(await message {
            try await commands.execute(EditEpic(epic: "Polish", name: "launch"), as: .user)
        } == "There is already an epic named “Launch” in Project ORG.")
        #expect(await message {
            try await commands.execute(CreateMilestone(epic: "Polish", name: "final"), as: .user)
        } == "There is already a milestone named “Final” in the epic “Polish”.")
    }

    @Test func aNameThatMeansSeveralIsRefusedUntilItIsClear() async throws {
        let commands = try await CommandLayer.withEpics()
        let work = try await commands.epic("Launch", in: "WORK")

        let error = await message { try await commands.epicDetails("Launch") }

        #expect(error?.hasPrefix("Several epics are named “Launch”: ") == true)
        #expect(error?.contains(work.id.uuidString) == true)
        #expect(try await commands.epicDetails("Launch", in: "WORK").epic == work)
        #expect(try await commands.epicDetails(work.id.uuidString).epic == work)
        #expect(await message { try await commands.epicDetails("Lunch", in: "ORG") }
            == "There is no epic “Lunch” in Project ORG. The epics are “Launch”, “Polish”.")
        #expect(await message {
            try await commands.execute(EditMilestone(milestone: "Beta", projectKey: "ORG", name: "RC"), as: .user)
        }?.hasPrefix("Several milestones are named “Beta”: “Launch” (") == true)
    }

    @Test func editingChangesWhatIsGivenAndClearsWhatIsListed() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(
            CreateEpic(
                name: "Launch", projectKey: "ORG", description: "Ship it", priority: .high, targetDay: .december(31),
                milestones: [NewMilestone(name: "Beta", description: "For friends", day: .december(24))]),
            as: .user)

        let epic = try await commands.execute(
            EditEpic(epic: "Launch", name: "Release", startDay: .december(1), clear: [.priority, .targetDay]),
            as: .user)
        #expect(epic.name == "Release")
        #expect(epic.description == "Ship it")
        #expect(epic.priority == nil)
        #expect(epic.startDay == .december(1))
        #expect(epic.targetDay == nil)
        let milestone = try await commands.execute(
            EditMilestone(milestone: "beta", description: "", day: .december(25)), as: .user)
        #expect(milestone.description == nil)
        #expect(milestone.day == .december(25))
        #expect(try await commands.execute(EditMilestone(milestone: "Beta", clear: [.day]), as: .user).day == nil)

        #expect(await message {
            try await commands.execute(EditEpic(epic: "Release", priority: .low, clear: [.priority]), as: .user)
        } == "Give a priority or clear it, not both.")
        #expect(await message {
            try await commands.execute(
                EditEpic(epic: "Release", targetDay: Day(year: 2026, month: 2, day: 30)), as: .user)
        } == "2026-02-30 is not a valid day.")
    }

    // MARK: The start day

    @Test(arguments: [("Europe/Moscow", 15), ("America/New_York", 14)])
    func anEpicWithoutAStartDayGetsTodayWhenItGoesInProgress(zone: String, day today: Int) async throws {
        // 2:00 on 15 December in Moscow.
        let clock = FixedWallClock(now: day(0, hour: 26), timeZone: try #require(TimeZone(identifier: zone)))
        let commands = CommandLayer(store: InMemoryTrackerStore(), clock: clock)
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        let planned = try await commands.epic("Launch", state: .planned)
        #expect(planned.startDay == nil)

        let started = try await commands.execute(EditEpic(epic: "Launch", state: .inProgress), as: .user)

        #expect(started.startDay == .december(today))
        #expect(try await commands.epic("Polish", state: .inProgress).startDay == .december(today))
    }

    @Test func aStartDayThatIsSetOrRemovedByHandStays() async throws {
        let commands = try await CommandLayer.withEpics()
        func edit(_ edit: EditEpic) async throws -> Epic { try await commands.execute(edit, as: .user) }

        _ = try await edit(EditEpic(epic: "Launch", startDay: .december(20)))
        #expect(try await edit(EditEpic(epic: "Launch", state: .inProgress)).startDay == .december(20))
        #expect(try await edit(EditEpic(epic: "Launch", clear: [.startDay])).startDay == nil)
        // It is in progress already.
        #expect(try await edit(EditEpic(epic: "Launch", name: "Release", state: .inProgress)).startDay == nil)
        #expect(try await edit(EditEpic(epic: "Polish", state: .completed)).startDay == nil)
    }

    // MARK: Order

    @Test func newOnesGoLastAndTheUserMovesThem() async throws {
        let commands = try await CommandLayer.withEpics()
        try await commands.epic("Third", milestones: ["A", "B", "C"])
        #expect(try await commands.epicOutline("ORG")
            == ["Launch: Alpha, Beta", "Polish: Beta, Final", "Third: A, B, C"])

        let moved = try await commands.execute(MoveEpic(epic: "Third", position: 0), as: .user)
        #expect(moved.map(\.name) == ["Third", "Launch", "Polish"])
        #expect(try await commands.lastEntry().summary == "Reordered Epic “Third”")
        _ = try await commands.execute(MoveEpic(epic: "Third", position: 1), as: .user)
        _ = try await commands.execute(MoveMilestone(milestone: "A", position: 2), as: .user)
        #expect(try await commands.epicOutline("ORG")
            == ["Launch: Alpha, Beta", "Third: B, C, A", "Polish: Beta, Final"])

        let entry = try await commands.lastEntry()
        _ = try await commands.execute(MoveMilestone(milestone: "A", position: 2), as: .user)
        #expect(try await commands.lastEntry() == entry)
        #expect(await message { try await commands.execute(MoveEpic(epic: "Third", position: 3), as: .user) }
            == "Use a position from 0 to 2.")
        try await commands.undoLastEntry()
        #expect(try await commands.epicOutline("ORG")[1] == "Third: A, B, C")
    }

    // MARK: Deleting

    @Test func deletingAnEpicTakesItsMilestonesAndUndoBringsAllBack() async throws {
        let commands = try await CommandLayer.withEpics()

        try await commands.execute(DeleteEpic(epic: "Launch"), as: .user)

        #expect(try await commands.epicOutline() == ["Polish: Beta, Final", "Report: Draft"])
        #expect(try await commands.lastEntry().summary == "Removed Epic “Launch”")
        // The name is free again, and so the deletion cannot be undone while another epic has it.
        let deletion = try await commands.lastEntry()
        try await commands.epic("Launch")
        let refused = await message { try await commands.execute(UndoChange(entryID: deletion.id), as: .user) }
        #expect(refused
            == "This change can no longer be undone: two epics of Project ORG would be named “Launch”.")
        try await commands.execute(DeleteEpic(epic: "Launch"), as: .user)
        try await commands.execute(UndoChange(entryID: deletion.id), as: .user)
        #expect(try await commands.epicOutline("ORG") == ["Launch: Alpha, Beta", "Polish: Beta, Final"])
    }

    @Test func undoNeverLeavesAMilestoneWithoutItsEpic() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        try await commands.epic("Launch")
        let creation = try await commands.lastEntry()
        _ = try await commands.execute(CreateMilestone(epic: "Launch", name: "Beta"), as: .user)
        #expect(await message { try await commands.execute(UndoChange(entryID: creation.id), as: .user) }
            == "This change can no longer be undone: the epic still has milestones, such as “Beta”.")

        try await commands.execute(DeleteMilestone(milestone: "Beta"), as: .user)
        let deletion = try await commands.lastEntry()
        #expect(deletion.summary == "Removed Milestone “Beta”")
        try await commands.execute(DeleteEpic(epic: "Launch"), as: .user)
        #expect(await message { try await commands.execute(UndoChange(entryID: deletion.id), as: .user) }
            == "This change can no longer be undone: the epic of the milestone “Beta” was deleted.")
    }

    // MARK: Projects

    @Test func epicsFollowTheirProjectIntoTrashAndBack() async throws {
        let commands = try await CommandLayer.withEpics()
        let id = try await commands.epicDetails("Report").epic.id.uuidString
        let work = try await commands.execute(DeleteProject(projectKey: "WORK"), as: .user)

        #expect(try await commands.epicOutline() == ["Launch: Alpha, Beta", "Polish: Beta, Final"])
        #expect(await message { try await commands.epicDetails("Report") }?.hasPrefix("There is no epic") == true)
        #expect(await message { try await commands.execute(DeleteEpic(epic: id), as: .user) }
            == "Project WORK “Work” is in Trash. Restore it from Trash first (restore_from_trash).")

        _ = try await commands.execute(RestoreFromTrash(item: work.id), as: .user)
        #expect(try await commands.epicOutline("WORK") == ["Report: Draft"])
    }

    @Test func deletingAProjectForGoodDeletesItsEpicsAndUndoRestoresThem() async throws {
        let store = InMemoryTrackerStore()
        let commands = try await CommandLayer.withEpics(makeCommandLayer(store: store))
        let work = try await commands.execute(DeleteProject(projectKey: "WORK"), as: .user)

        _ = try await commands.execute(DeleteFromTrash(item: work.id), as: .user)
        #expect(try await commands.lastEntry().summary == "Deleted Project WORK “Work” permanently")
        #expect(try await store.load().filter { [.epic, .milestone].contains($0.id.kind) }.count == 6)
        try await commands.undoLastEntry()
        #expect(try await store.load().filter { [.epic, .milestone].contains($0.id.kind) }.count == 8)
    }

    @Test func undoingTheCreationOfAProjectIsRefusedWhileItHasEpics() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        let creation = try await commands.lastEntry()
        try await commands.epic("Launch")

        #expect(await message { try await commands.execute(UndoChange(entryID: creation.id), as: .user) }
            == "This change can no longer be undone: the Project still has epics, such as “Launch”.")
    }
}
