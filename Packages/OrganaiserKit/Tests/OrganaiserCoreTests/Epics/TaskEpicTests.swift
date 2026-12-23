import Foundation
import OrganaiserCore
import Testing

/// The epic and the milestone of a Task. The milestone always belongs to the epic.
struct TaskEpicTests {
    private func tracker() async throws -> CommandLayer { try await CommandLayer.withEpics() }

    private func refusal(_ commands: CommandLayer, _ fields: TaskFields) async -> String? {
        await message { try await commands.update("ORG-1", fields) }?
            .replacingOccurrences(of: "updates[0] (ORG-1): ", with: "")
            .replacingOccurrences(of: " Nothing was changed.", with: "")
    }

    // MARK: Setting

    @Test func newTasksGetAnEpicAndAMilestoneByName() async throws {
        let commands = try await tracker()

        _ = try await commands.execute(
            CreateTasks([
                NewTask(title: "A", fields: TaskFields(projectKey: "ORG", epic: "launch", milestone: "beta")),
                NewTask(title: "B", fields: TaskFields(projectKey: "ORG", epic: "Polish"))
            ]), as: .user)

        #expect(try await commands.place(of: "ORG-2") == "Launch / Beta")
        #expect(try await commands.place(of: "ORG-3") == "Polish / -")
    }

    @Test func anotherEpicTakesTheMilestoneAway() async throws {
        let commands = try await tracker()
        try await commands.update("ORG-1", TaskFields(epic: "Launch", milestone: "Beta"))

        // The same epic again, or any other change, keeps it.
        try await commands.update("ORG-1", TaskFields(priority: .high, epic: "Launch"))
        #expect(try await commands.place(of: "ORG-1") == "Launch / Beta")
        // “Polish” has a milestone “Beta” too, but that is another one.
        try await commands.update("ORG-1", TaskFields(epic: "Polish"))
        #expect(try await commands.place(of: "ORG-1") == "Polish / -")
        try await commands.update("ORG-1", TaskFields(epic: "Launch", milestone: "Alpha"))
        #expect(try await commands.place(of: "ORG-1") == "Launch / Alpha")

        let task = try await commands.update("ORG-1", clear: [.epic])
        #expect(task.epicID == nil)
        #expect(task.milestoneID == nil)
        try await commands.undoLastEntry()
        #expect(try await commands.place(of: "ORG-1") == "Launch / Alpha")
        try await commands.update("ORG-1", clear: [.milestone])
        #expect(try await commands.place(of: "ORG-1") == "Launch / -")
    }

    @Test func aMilestoneAloneBringsItsEpic() async throws {
        let commands = try await tracker()

        // Without an epic the name has to be clear in the Project.
        try await commands.update("ORG-1", TaskFields(milestone: "Final"))
        #expect(try await commands.place(of: "ORG-1") == "Polish / Final")
        // With one the name means a milestone of that epic.
        try await commands.update("ORG-1", TaskFields(milestone: "Beta"))
        #expect(try await commands.place(of: "ORG-1") == "Polish / Beta")
        // An id says which one is meant, so the Task follows it.
        let alpha = try await commands.epicDetails("Launch").milestones[0].milestone
        try await commands.update("ORG-1", TaskFields(milestone: alpha.id.uuidString))
        #expect(try await commands.place(of: "ORG-1") == "Launch / Alpha")
    }

    @Test func whatDoesNotFitTogetherIsRefused() async throws {
        let commands = try await tracker()
        let alpha = try await commands.epicDetails("Launch").milestones[0].milestone.id.uuidString
        let report = try await commands.epicDetails("Report")

        #expect(await refusal(commands, TaskFields(milestone: "Beta"))?
            .hasPrefix("Several milestones are named “Beta”: “Launch” (") == true)
        #expect(await refusal(commands, TaskFields(epic: "Polish", milestone: "Alpha")) == """
            There is no milestone “Alpha” in the epic “Polish”. The milestones are “Beta”, “Final”.
            """)
        #expect(await refusal(commands, TaskFields(epic: "Polish", milestone: alpha))
            == "The milestone “Alpha” is in the epic “Launch”, not in “Polish”.")
        #expect(await refusal(commands, TaskFields(epic: "Report")) == """
            There is no epic “Report” in Project ORG. The epics are “Launch”, “Polish”. create_epic adds one.
            """)
        #expect(await refusal(commands, TaskFields(epic: report.id.uuidString))
            == "“Report” is an epic of Project WORK, not of Project ORG.")
        #expect(await refusal(commands, TaskFields(milestone: report.milestones[0].id.uuidString))
            == "“Report” is an epic of Project WORK, not of Project ORG.")
        #expect(await message { try await commands.update("ORG-1", TaskFields(epic: "Launch"), clear: [.epic]) }?
            .contains("Give an epic or clear it, not both.") == true)
        #expect(await message { try await commands.update("ORG-1", TaskFields(milestone: "Final"), clear: [.epic]) }?
            .contains("Give a milestone or clear the epic, not both.") == true)
        #expect(await message {
            try await commands.execute(
                CreateTasks([NewTask(title: "Loose", fields: TaskFields(epic: "Launch"))]), as: .user)
        }?.contains("Only Tasks of a Project can be in an epic") == true)
        #expect(await message {
            try await commands.execute(
                CreateTasks([NewTask(title: "Loose", fields: TaskFields(milestone: "Final"))]), as: .user)
        }?.contains("Only Tasks of a Project can be in an epic") == true)
        #expect(try await commands.place(of: "ORG-1") == "- / -")
    }

    // MARK: Moving to another Project

    @Test func movingToAnotherProjectClearsBothInTheSameUndoableStep() async throws {
        let commands = try await tracker()
        try await commands.update("ORG-1", TaskFields(epic: "Launch", milestone: "Beta"))

        let moved = try await commands.execute(MoveTaskToProject(task: "ORG-1", projectKey: "WORK"), as: .user)

        #expect(moved.epicID == nil)
        #expect(moved.milestoneID == nil)
        try await commands.undoLastEntry()
        #expect(try await commands.place(of: "ORG-1") == "Launch / Beta")
        // An epic given in the same step is one of the new Project.
        try await commands.update("ORG-1", TaskFields(projectKey: "WORK", epic: "Report", milestone: "Draft"))
        #expect(try await commands.place(of: "ORG-1") == "Report / Draft")
        try await commands.update("ORG-1", clear: [.projectKey])
        #expect(try await commands.place(of: "ORG-1") == "- / -")
    }

    // MARK: Deleting and moving epics and milestones

    @Test func deletingAnEpicKeepsItsTasksAndUndoPutsThemBackWhateverChangedSince() async throws {
        let commands = try await tracker()
        try await commands.update("ORG-1", TaskFields(epic: "Launch", milestone: "Beta"))
        try await commands.execute(DeleteEpic(epic: "Launch"), as: .user)
        let deletion = try await commands.lastEntry()

        #expect(try await commands.place(of: "ORG-1") == "- / -")
        #expect(try await commands.execute(GetTask(task: "ORG-1"), as: .user).task.epicID == nil)
        try await commands.update("ORG-1", TaskFields(priority: .high))

        try await commands.execute(UndoChange(entryID: deletion.id), as: .user)
        #expect(try await commands.place(of: "ORG-1") == "Launch / Beta")
    }

    @Test func deletingAMilestoneLeavesItsTasksInTheEpic() async throws {
        let commands = try await tracker()
        try await commands.update("ORG-1", TaskFields(epic: "Launch", milestone: "Beta"))

        try await commands.execute(DeleteMilestone(milestone: "Beta", epic: "Launch"), as: .user)
        #expect(try await commands.place(of: "ORG-1") == "Launch / -")
        try await commands.undoLastEntry()
        #expect(try await commands.place(of: "ORG-1") == "Launch / Beta")
    }

    @Test func aMilestoneMovesToAnotherEpicWithItsTasks() async throws {
        let commands = try await tracker()
        try await commands.update("ORG-1", TaskFields(epic: "Launch", milestone: "Alpha"))
        _ = try await commands.execute(DeleteTask(task: "ORG-1"), as: .user)

        let there = try await commands.execute(
            MoveMilestone(milestone: "Alpha", toEpic: "Polish", position: 1), as: .user)

        #expect(there.map(\.name) == ["Beta", "Alpha", "Final"])
        #expect(try await commands.epicOutline("ORG") == ["Launch: Beta", "Polish: Beta, Alpha, Final"])
        let trash = try await commands.execute(ListTrash(), as: .user)
        _ = try await commands.execute(RestoreFromTrash(item: trash[0].id), as: .user)
        #expect(try await commands.place(of: "ORG-1") == "Polish / Alpha")
        #expect(await message {
            try await commands.execute(MoveMilestone(milestone: "Beta", epic: "Launch", toEpic: "Polish"), as: .user)
        } == "There is already a milestone named “Beta” in the epic “Polish”.")
        #expect(await message {
            try await commands.execute(MoveMilestone(milestone: "Alpha", toEpic: "Report"), as: .user)
        }?.hasPrefix("There is no epic “Report” in Project ORG. The epics are “Launch”, “Polish”.") == true)
    }

    @Test func undoNeverGivesATaskAnEpicThatIsGone() async throws {
        let commands = try await tracker()
        try await commands.update("ORG-1", TaskFields(epic: "Launch"))
        try await commands.update("ORG-1", TaskFields(epic: "Polish"))
        let change = try await commands.lastEntry()
        try await commands.execute(DeleteEpic(epic: "Launch"), as: .user)

        #expect(await message { try await commands.execute(UndoChange(entryID: change.id), as: .user) }
            == "This change can no longer be undone: Task ORG-1 would get an epic that does not exist.")
        #expect(try await commands.place(of: "ORG-1") == "Polish / -")
    }

    // MARK: Progress

    @Test func progressLeavesOutCanceledTasksAndThoseInTrash() async throws {
        let commands = try await tracker()
        func add(_ title: String, _ category: StatusCategory, _ milestone: String? = nil) async throws -> Task {
            try await commands.execute(
                CreateTasks([NewTask(title: title, fields: TaskFields(
                    projectKey: "ORG", category: category, epic: "Launch", milestone: milestone))]), as: .user)[0]
        }
        _ = try await add("Done", .completed, "Alpha")
        _ = try await add("Dropped", .canceled, "Alpha")
        _ = try await add("Dropped too", .canceled, "Beta")
        _ = try await add("Under way", .started)
        let trashed = try await add("Trashed", .completed)
        _ = try await commands.execute(DeleteTask(task: trashed.key.description), as: .user)

        let launch = try await commands.epicDetails("Launch")

        #expect(launch.progress == TaskProgress(completed: 1, total: 2))
        #expect(launch.milestones.map(\.progress) == [TaskProgress(completed: 1, total: 1), nil])
        #expect(try await commands.epicDetails("Polish").progress == nil)
    }

    // MARK: The timeline

    @Test func theTimelineTellsWhatHappenedWithTheNamesOfThen() async throws {
        let clock = FixedWallClock(now: day(0, hour: 10))
        let commands = try await CommandLayer.withEpics(CommandLayer(store: InMemoryTrackerStore(), clock: clock))
        func update(_ fields: TaskFields = TaskFields(), clear: [ClearableTaskField]? = nil) async throws {
            clock.advance(by: 60)
            try await commands.update("ORG-1", fields, clear: clear)
        }
        try await update(TaskFields(epic: "Launch", milestone: "Beta"))
        _ = try await commands.execute(EditEpic(epic: "Launch", name: "Release"), as: .user)
        try await update(TaskFields(epic: "Polish"))
        try await update(clear: [.epic])
        try await commands.execute(DeleteEpic(epic: "Release"), as: .user)
        try await commands.execute(DeleteEpic(epic: "Polish"), as: .user)

        let timeline = try await commands.execute(GetTask(task: "ORG-1"), as: .user).timeline

        #expect(timeline.items.dropFirst().map(\.text) == [
            "Set the epic to “Launch”, set the milestone to “Beta”",
            "Changed the epic from “Release” to “Polish”, removed the milestone (“Beta”)",
            "Removed the epic (“Polish”)"
        ])
    }
}
