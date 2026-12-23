import Foundation
import OrganaiserCore
import Testing

struct ChecklistPromotionTests {
    @Test func promotingCreatesATaskInBacklogInTheSameProjectAndRemovesTheItem() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Ship the MVP", projectKey: "ORG"), as: .user)
        let statuses = try await commands.execute(ListStatuses(projectKey: "ORG"), as: .user)
        _ = try await commands.execute(MoveTask(task: "ORG-1", statusID: statuses[1].id), as: .user)
        let parent = try await commands.execute(AddChecklistItem(task: "ORG-1", title: "Write tests"), as: .user)
        _ = try await commands.execute(AddChecklistItem(task: "ORG-1", title: "Write the release notes"), as: .user)

        let promoted = try await commands.execute(
            PromoteChecklistItem(task: "ORG-1", item: parent.checklistItems[0].id), as: .user
        )

        #expect(promoted.key.description == "ORG-2")
        #expect(promoted.title == "Write tests")
        #expect(promoted.projectID == parent.projectID)
        let board = try await commands.execute(ListTasks(.board(.project("ORG"))), as: .user)
        #expect(board.category(of: board.groups[0]) == .backlog)
        #expect(board.groups[0].tasks.map(\.key.description) == ["ORG-2"])
        let items = try await commands.execute(GetTask(task: "ORG-1"), as: .user).task.checklistItems
        #expect(items.map(\.title) == ["Write the release notes"])
    }

    @Test func promotingFromAnUntriagedTaskCreatesAnUntriagedTask() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Plan the trip"), as: .user)
        let parent = try await commands.execute(AddChecklistItem(task: "T-1", title: "Book flights"), as: .user)

        let promoted = try await commands.execute(
            PromoteChecklistItem(task: "T-1", item: parent.checklistItems[0].id), as: .user
        )

        #expect(promoted.key.description == "T-2")
        #expect(promoted.projectID == nil)
        #expect(try await commands.execute(GetTask(task: "T-2"), as: .user).status.category == .backlog)
    }

    @Test func aTickedItemIsPromotedToo() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Plan the trip"), as: .user)
        let parent = try await commands.execute(AddChecklistItem(task: "T-1", title: "Book flights"), as: .user)
        let item = parent.checklistItems[0].id
        _ = try await commands.execute(SetChecklistItemDone(task: "T-1", item: item, isDone: true), as: .user)

        let promoted = try await commands.execute(PromoteChecklistItem(task: "T-1", item: item), as: .user)

        let details = try await commands.execute(GetTask(task: promoted.key.description), as: .user)
        #expect(details.status.category == .backlog)
        #expect(try await commands.execute(GetTask(task: "T-1"), as: .user).task.checklistItems.isEmpty)
    }
}
