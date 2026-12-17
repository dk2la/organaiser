import Foundation
import OrganaiserCore
import Testing

struct ChecklistTrashTests {
    @Test func theChecklistOfATaskInTrashCannotBeChanged() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Plan the trip"), as: .user)
        let task = try await commands.execute(AddChecklistItem(task: "T-1", title: "Book flights"), as: .user)
        let item = try #require(task.checklistItems.first).id
        _ = try await commands.execute(DeleteTask(task: "T-1"), as: .user)
        let inTrash = CommandError.inTrash("Task T-1 “Plan the trip”")

        await #expect(throws: inTrash) {
            try await commands.execute(AddChecklistItem(task: "T-1", title: "Book a hotel"), as: .user)
        }
        await #expect(throws: inTrash) {
            try await commands.execute(SetChecklistItemDone(task: "T-1", item: item, isDone: true), as: .user)
        }
        await #expect(throws: inTrash) {
            try await commands.execute(PromoteChecklistItem(task: "T-1", item: item), as: .user)
        }
    }

    @Test func aRestoredTaskKeepsItsChecklist() async throws {
        let commands = makeCommandLayer()
        let created = try await commands.execute(CreateTask(title: "Plan the trip"), as: .user)
        _ = try await commands.execute(AddChecklistItem(task: "T-1", title: "Book flights"), as: .user)
        _ = try await commands.execute(DeleteTask(task: "T-1"), as: .user)

        _ = try await commands.execute(RestoreFromTrash(item: created.id), as: .user)

        let task = try await commands.execute(GetTask(task: "T-1"), as: .user).task
        #expect(task.checklistItems.map(\.title) == ["Book flights"])
    }
}
