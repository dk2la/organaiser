import Foundation
import OrganaiserCore
import Testing

struct ChecklistTests {
    @Test func aNewTaskHasAnEmptyChecklist() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Plan the trip"), as: .user)

        #expect(try await commands.execute(GetTask(task: "T-1"), as: .user).task.checklistItems.isEmpty)
    }

    @Test func checklistItemsAreAddedInOrderAndStartUnticked() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Plan the trip"), as: .user)

        _ = try await commands.execute(AddChecklistItem(task: "T-1", title: "Book flights"), as: .user)
        _ = try await commands.execute(AddChecklistItem(task: "t-1", title: "  Book a hotel "), as: .user)

        let items = try await commands.execute(GetTask(task: "T-1"), as: .user).task.checklistItems
        #expect(items.map(\.title) == ["Book flights", "Book a hotel"])
        #expect(items.map(\.isDone) == [false, false])
    }

    @Test func aChecklistItemNeedsATitle() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Plan the trip"), as: .user)

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(AddChecklistItem(task: "T-1", title: "  "), as: .user)
        }

        #expect(error == .validation(field: "title", message: "A Checklist item needs a title."))
    }

    @Test func addingToAnUnknownTaskFails() async throws {
        let commands = makeCommandLayer()

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(AddChecklistItem(task: "T-9", title: "Book flights"), as: .user)
        }

        #expect(error == .notFound("The Task “T-9”"))
    }
}
