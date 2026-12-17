import Foundation
import OrganaiserCore
import Testing

struct EditTaskTests {
    @Test func theUserAddsADescriptionToATask() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)

        try await commands.execute(EditTask(task: "T-1", description: "Oat milk, 2 litres"), as: .user)

        let details = try await commands.execute(GetTask(task: "T-1"), as: .user)
        #expect(details.task.description == "Oat milk, 2 litres")
        #expect(details.task.title == "Buy milk")
    }
}

struct EditTaskRulesTests {
    @Test func theTitleIsChangedAndTrimmedAndTheDescriptionKept() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        try await commands.execute(EditTask(task: "T-1", description: "Oat"), as: .user)

        try await commands.execute(EditTask(task: "t-1", title: "  Buy oat milk "), as: .user)

        let task = try await commands.execute(GetTask(task: "T-1"), as: .user).task
        #expect(task.title == "Buy oat milk")
        #expect(task.description == "Oat")
    }

    @Test func anEmptyDescriptionRemovesIt() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        try await commands.execute(EditTask(task: "T-1", description: "Oat"), as: .user)

        try await commands.execute(EditTask(task: "T-1", description: "  "), as: .user)

        #expect(try await commands.execute(GetTask(task: "T-1"), as: .user).task.description == nil)
    }

    @Test func anEmptyTitleIsRefusedAndChangesNothing() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)

        await #expect(throws: CommandError.validation(field: "title", message: "A Task needs a title.")) {
            try await commands.execute(EditTask(task: "T-1", title: " ", description: "Oat"), as: .user)
        }

        let task = try await commands.execute(GetTask(task: "T-1"), as: .user).task
        #expect(task.title == "Buy milk")
        #expect(task.description == nil)
    }

    @Test func anUnknownTaskKeyIsNotFound() async throws {
        let commands = makeCommandLayer()

        await #expect(throws: CommandError.notFound("The Task “T-9”")) {
            try await commands.execute(EditTask(task: "T-9", title: "X"), as: .user)
        }
    }

    @Test func aTaskCanBeReferredToByItsID() async throws {
        let commands = makeCommandLayer()
        let created = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)

        try await commands.execute(EditTask(task: created.id.uuidString, title: "Buy bread"), as: .user)

        #expect(try await commands.execute(GetTask(task: "T-1"), as: .user).task.title == "Buy bread")
    }

    @Test func anEditIsLoggedWithItsActorAndCanBeUndone() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)

        try await commands.execute(EditTask(task: "T-1", description: "Oat"), as: .agent(name: "Claude"))

        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(entry.commandName == "edit_task")
        #expect(entry.actor == .agent(name: "Claude"))
        #expect(entry.summary == "Changed Task T-1 “Buy milk”")
        try await commands.execute(UndoChange(entryID: entry.id), as: .user)
        #expect(try await commands.execute(GetTask(task: "T-1"), as: .user).task.description == nil)
    }

    @Test func anEditThatChangesNothingIsNotLogged() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)

        try await commands.execute(EditTask(task: "T-1", title: "Buy milk"), as: .user)

        #expect(try await commands.execute(ListActivityLog(), as: .user).count == 1)
    }
}
