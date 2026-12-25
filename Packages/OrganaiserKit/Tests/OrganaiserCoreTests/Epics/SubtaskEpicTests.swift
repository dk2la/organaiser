import Foundation
import OrganaiserCore
import Testing

/// The epic of a subtask: a new one takes that of its parent, and it is left behind with the Project.
struct SubtaskEpicTests {
    /// ORG-1 is in the milestone “Beta” of the epic “Launch”.
    private func tracker() async throws -> CommandLayer {
        let commands = try await CommandLayer.withEpics()
        try await commands.update("ORG-1", TaskFields(epic: "Launch", milestone: "Beta"))
        return commands
    }

    private func create(_ commands: CommandLayer, _ fields: TaskFields, _ subtasks: NewTask...) async throws {
        _ = try await commands.execute(
            CreateTasks([NewTask(title: "New", fields: fields, subtasks: subtasks)]), as: .user)
    }

    @Test func aNewSubtaskTakesTheEpicOfItsParentAtEveryDepth() async throws {
        let commands = try await tracker()

        try await create(commands, TaskFields(parent: "ORG-1"), NewTask(title: "Below"))

        // The milestone is the parent's own.
        #expect(try await commands.place(of: "ORG-2") == "Launch / -")
        #expect(try await commands.place(of: "ORG-3") == "Launch / -")
    }

    @Test func aPromotedChecklistItemTakesTheEpicToo() async throws {
        let commands = try await tracker()
        let task = try await commands.execute(AddChecklistItem(task: "ORG-1", title: "Grown"), as: .user)

        let promoted = try await commands.execute(
            PromoteChecklistItem(task: "ORG-1", item: task.checklistItems[0].id), as: .user)

        #expect(try await commands.place(of: promoted.key.description) == "Launch / -")
    }

    @Test func whatIsGivenCountsBeforeTheEpicOfTheParent() async throws {
        let commands = try await tracker()

        try await create(commands, TaskFields(epic: "Polish", parent: "ORG-1"))
        try await create(commands, TaskFields(milestone: "Final", parent: "ORG-1"))
        try await create(commands, TaskFields(projectKey: "org", parent: "ORG-1"))

        #expect(try await commands.place(of: "ORG-2") == "Polish / -")
        #expect(try await commands.place(of: "ORG-3") == "Polish / Final")
        #expect(try await commands.place(of: "ORG-4") == "Launch / -")
    }

    @Test func aSubtaskInAnotherProjectHasNoEpic() async throws {
        let commands = try await tracker()

        try await create(commands, TaskFields(projectKey: "WORK", parent: "ORG-1"))

        #expect(try await commands.place(of: "WORK-1") == "- / -")
    }

    @Test func aDeletedEpicIsNotTaken() async throws {
        let commands = try await tracker()
        try await commands.execute(DeleteEpic(epic: "Launch"), as: .user)

        try await create(commands, TaskFields(parent: "ORG-1"))

        #expect(try await commands.place(of: "ORG-2") == "- / -")
    }

    @Test func anExistingTaskKeepsItsEpicWhenItBecomesASubtask() async throws {
        let commands = try await tracker()
        try await create(commands, TaskFields(projectKey: "ORG", epic: "Polish"))
        try await create(commands, TaskFields(projectKey: "ORG"))

        try await commands.update("ORG-2", TaskFields(parent: "ORG-1"))
        try await commands.update("ORG-3", TaskFields(parent: "ORG-1"))

        #expect(try await commands.place(of: "ORG-2") == "Polish / -")
        #expect(try await commands.place(of: "ORG-3") == "- / -")
    }

    @Test func movingAParentClearsEpicAndMilestoneOfItsSubtasksInTheSameStep() async throws {
        let commands = try await tracker()
        try await create(
            commands, TaskFields(epic: "Launch", milestone: "Alpha", parent: "ORG-1"),
            NewTask(title: "Below", fields: TaskFields(epic: "Polish", milestone: "Final")))

        _ = try await commands.execute(MoveTaskToProject(task: "ORG-1", projectKey: "WORK"), as: .user)

        for key in ["WORK-1", "WORK-2", "WORK-3"] {
            let task = try await commands.execute(ListTasks(), as: .user).groups.flatMap(\.tasks)
                .first { $0.key.description == key }
            #expect(task != nil)
            #expect(task?.epicID == nil)
            #expect(try await commands.place(of: key) == "- / -")
        }
        try await commands.undoLastEntry()
        #expect(try await commands.place(of: "ORG-1") == "Launch / Beta")
        #expect(try await commands.place(of: "ORG-2") == "Launch / Alpha")
        #expect(try await commands.place(of: "ORG-3") == "Polish / Final")
    }
}
