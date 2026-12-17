import Foundation
import OrganaiserCore
import Testing

struct CreateTaskTests {
    @Test func aTaskWithOnlyATitleLandsInBacklogWithKeyT1() async throws {
        let commands = makeCommandLayer()

        let task = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)

        #expect(task.key.description == "T-1")
        let board = try await commands.execute(ListBoard(), as: .user)
        #expect(board.columns.first?.status.name == "Backlog")
        #expect(board.columns.first?.tasks.map(\.title) == ["Buy milk"])
    }

    @Test func taskKeysCountUpWithoutAProject() async throws {
        let commands = makeCommandLayer()

        _ = try await commands.execute(CreateTask(title: "One"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Two"), as: .user)
        let third = try await commands.execute(CreateTask(title: "Three"), as: .user)

        #expect(third.key.description == "T-3")
        let backlog = try await commands.execute(ListBoard(), as: .user).columns[0]
        #expect(backlog.tasks.map(\.key.description) == ["T-1", "T-2", "T-3"])
    }

    @Test func taskKeyNumbersContinueAfterTheAppRestarts() async throws {
        let store = InMemoryTrackerStore()
        _ = try await makeCommandLayer(store: store).execute(CreateTask(title: "Before restart"), as: .user)

        let afterRestart = makeCommandLayer(store: store)
        let task = try await afterRestart.execute(CreateTask(title: "After restart"), as: .user)

        #expect(task.key.description == "T-2")
    }

    @Test func theTitleIsTrimmed() async throws {
        let commands = makeCommandLayer()

        let task = try await commands.execute(CreateTask(title: "  Call Anna \n"), as: .user)

        #expect(task.title == "Call Anna")
    }

    @Test(arguments: ["", "   ", "\n\t"])
    func anEmptyTitleIsAValidationErrorAndChangesNothing(title: String) async throws {
        let commands = makeCommandLayer()

        await #expect(throws: CommandError.validation(field: "title", message: "A Task needs a title.")) {
            try await commands.execute(CreateTask(title: title), as: .user)
        }

        let board = try await commands.execute(ListBoard(), as: .user)
        #expect(board.columns.allSatisfy { $0.tasks.isEmpty })
        #expect(try await commands.execute(ListActivityLog(), as: .user).isEmpty)
        let next = try await commands.execute(CreateTask(title: "Real"), as: .user)
        #expect(next.key.description == "T-1")
    }

    @Test func theValidationErrorHasAMessageForTheUser() {
        let error = CommandError.validation(field: "title", message: "A Task needs a title.")

        #expect(error.localizedDescription == "A Task needs a title.")
    }
}
