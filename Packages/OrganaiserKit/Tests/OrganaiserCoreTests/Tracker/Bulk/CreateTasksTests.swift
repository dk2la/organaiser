import Foundation
import OrganaiserCore
import Testing

struct CreateTasksTests {
    private let friday = Day(year: 2027, month: 1, day: 15)

    /// Project ORG.
    private func commandsWithProject() async throws -> CommandLayer {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        return commands
    }

    @Test func eachTaskGetsItsOwnFields() async throws {
        let commands = try await commandsWithProject()
        let note = try await commands.execute(CreateNote(title: "Meeting"), as: .user)

        let created = try await commands.execute(CreateTasks([
            NewTask(title: " Ship it ", note: note.id, fields: TaskFields(
                projectKey: "org", status: "in progress", description: " Soon ", priority: .high,
                deadline: friday, plannedDate: friday.adding(days: -1))),
            NewTask(title: "Buy milk"),
            NewTask(title: "Old plan", fields: TaskFields(projectKey: "ORG", category: .completed))
        ]), as: .user)

        #expect(created.map(\.key.description) == ["ORG-1", "T-1", "ORG-2"])
        #expect(created.map(\.title) == ["Ship it", "Buy milk", "Old plan"])
        let details = try await commands.execute(GetTask(task: "ORG-1"), as: .user)
        #expect(details.note?.id == note.id)
        #expect(details.task.description == "Soon")
        #expect(details.task.priority == .high)
        #expect(details.task.deadline == friday)
        #expect(details.task.plannedDate == Day(year: 2027, month: 1, day: 14))
        #expect(try await commands.statusName(of: "ORG-1") == "In Progress")
        #expect(try await commands.statusName(of: "T-1") == "Backlog")
        #expect(try await commands.statusName(of: "ORG-2") == "Done")
        #expect(created[2].doneAt != nil)
    }

    @Test func aStatusCanBeGivenByItsID() async throws {
        let commands = try await commandsWithProject()
        let toDo = try await commands.status("To Do", in: "ORG")

        _ = try await commands.execute(CreateTasks([
            NewTask(title: "Plan", fields: TaskFields(projectKey: "ORG", status: toDo.id.uuidString))
        ]), as: .user)

        #expect(try await commands.statusName(of: "ORG-1") == "To Do")
    }

    @Test func allTasksAreOneEntryAndOneUndo() async throws {
        let commands = makeCommandLayer()

        _ = try await commands.execute(
            CreateTasks([NewTask(title: "One"), NewTask(title: "Two")]), as: .agent(name: "Claude"))

        let log = try await commands.execute(ListActivityLog(), as: .user)
        #expect(log.map(\.commandName) == ["create_tasks"])
        #expect(log.first?.actor == .agent(name: "Claude"))
        try await commands.execute(UndoChange(entryID: try #require(log.first).id), as: .user)
        #expect(try await commands.execute(ListTasks(.board()), as: .user).groups.allSatisfy { $0.tasks.isEmpty })
    }

    @Test(arguments: [
        (NewTask(title: "  "), "tasks[1]: A Task needs a title. Nothing was changed."),
        (NewTask(title: "Two", fields: TaskFields(projectKey: "NOPE")),
         "tasks[1] (Two): Project NOPE was not found. Nothing was changed."),
        (NewTask(title: "Two", fields: TaskFields(deadline: Day(year: 2027, month: 2, day: 30))),
         "tasks[1] (Two): 2027-02-30 is not a valid day. Nothing was changed.")
    ])
    func anInvalidTaskIsNamedAndNothingIsCreated(invalid: NewTask, message: String) async throws {
        let commands = makeCommandLayer()

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(CreateTasks([NewTask(title: "One"), invalid]), as: .user)
        }

        #expect(error?.localizedDescription == message)
        #expect(try await commands.execute(ListActivityLog(), as: .user).isEmpty)
        // The key of the Task that was not created is still free.
        #expect(try await commands.execute(CreateTask(title: "Next"), as: .user).key.description == "T-1")
    }

    @Test func anEmptyListIsAnError() async throws {
        let error = await #expect(throws: CommandError.self) {
            try await makeCommandLayer().execute(CreateTasks([]), as: .user)
        }
        #expect(error?.field == "tasks")
    }
}
