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

    @Test func aTaskCanBeCreatedInAnotherStatus() async throws {
        let commands = makeCommandLayer()
        let statuses = try await commands.execute(ListStatuses(), as: .user)
        let inProgress = try #require(statuses.first { $0.name == "In Progress" })

        _ = try await commands.execute(CreateTask(title: "Already started", statusID: inProgress.id), as: .user)

        let board = try await commands.execute(ListBoard(), as: .user)
        let column = try #require(board.columns.first { $0.status.id == inProgress.id })
        #expect(column.tasks.map(\.title) == ["Already started"])
    }

    @Test func aTaskCreatedInDoneIsCompletedNow() async throws {
        let commands = makeCommandLayer()
        let statuses = try await commands.execute(ListStatuses(), as: .user)
        let done = try #require(statuses.first { $0.category == .completed })

        let task = try await commands.execute(CreateTask(title: "Already done", statusID: done.id), as: .user)

        #expect(task.doneAt != nil)
    }

    @Test func anUnknownStatusIsRefused() async throws {
        let commands = makeCommandLayer()

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(CreateTask(title: "Lost", statusID: UUID()), as: .user)
        }
        guard case .validation(let field, _)? = error else { Issue.record("not a validation error"); return }
        #expect(field == "statusID")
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

    @Test func aTaskCanBeCreatedWithADeadlineAndAPlannedDateInOneLogEntry() async throws {
        let commands = makeCommandLayer()

        let task = try await commands.execute(
            CreateTask(title: "Send the report", deadline: Day("2026-12-18"), plannedDate: Day("2026-12-17")),
            as: .user)

        let stored = try await commands.execute(GetTask(task: "T-1"), as: .user).task
        #expect(stored.deadline == Day("2026-12-18"))
        #expect(stored.plannedDate == Day("2026-12-17"))
        #expect(task == stored)
        #expect(try await commands.execute(ListActivityLog(), as: .user).count == 1)
    }

    @Test func anInvalidDeadlineOrPlannedDateIsAValidationError() async throws {
        let commands = makeCommandLayer()
        let invalid = Day(year: 2026, month: 2, day: 30)

        await #expect(throws: CommandError.validation(field: "deadline", message: "2026-02-30 is not a valid day.")) {
            try await commands.execute(CreateTask(title: "One", deadline: invalid), as: .user)
        }
        await #expect(
            throws: CommandError.validation(field: "plannedDate", message: "2026-02-30 is not a valid day.")
        ) {
            try await commands.execute(CreateTask(title: "One", plannedDate: invalid), as: .user)
        }
        #expect(try await commands.execute(ListActivityLog(), as: .user).isEmpty)
    }
}
