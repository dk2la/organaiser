import Foundation
import OrganaiserCore
import Testing

struct ChecklistActivityTests {
    @Test func theBoardCardShowsChecklistProgress() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Plan the trip"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        var task = try await commands.execute(AddChecklistItem(task: "T-1", title: "A"), as: .user)
        for title in ["B", "C", "D", "E"] {
            task = try await commands.execute(AddChecklistItem(task: "T-1", title: title), as: .user)
        }
        for item in task.checklistItems.prefix(2) {
            _ = try await commands.execute(SetChecklistItemDone(task: "T-1", item: item.id, isDone: true), as: .user)
        }

        let cards = try await commands.execute(ListTasks(.board()), as: .user).groups[0].tasks
        #expect(cards.map { $0.checklistProgress?.description } == ["2/5", nil])
    }

    /// Each checklist command on Task T-1 (which has items “A” and “B”, “B” ticked), with its MCP tool name.
    private static func checklistCommands(items: [ChecklistItem.ID]) -> [(any Command, String)] {
        [
            (AddChecklistItem(task: "T-1", title: "C"), "add_checklist_item"),
            (SetChecklistItemDone(task: "T-1", item: items[0], isDone: true), "set_checklist_item_done"),
            (EditChecklistItem(task: "T-1", item: items[0], title: "A2"), "edit_checklist_item"),
            (MoveChecklistItem(task: "T-1", item: items[0], position: 1), "move_checklist_item"),
            (RemoveChecklistItem(task: "T-1", item: items[1]), "remove_checklist_item"),
            (PromoteChecklistItem(task: "T-1", item: items[0]), "promote_checklist_item")
        ]
    }

    @Test(arguments: 0..<6)
    func everyChecklistChangeIsLoggedWithItsActorAndCanBeUndone(commandIndex: Int) async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Plan the trip"), as: .user)
        _ = try await commands.execute(AddChecklistItem(task: "T-1", title: "A"), as: .user)
        let task = try await commands.execute(AddChecklistItem(task: "T-1", title: "B"), as: .user)
        let ids = task.checklistItems.map(\.id)
        _ = try await commands.execute(SetChecklistItemDone(task: "T-1", item: ids[1], isDone: true), as: .user)
        let boardBefore = try await commands.execute(ListTasks(.board()), as: .user)
        let (command, name) = Self.checklistCommands(items: ids)[commandIndex]

        _ = try await commands.execute(command, as: .agent(name: "Claude"))

        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(entry.commandName == name)
        #expect(entry.actor == .agent(name: "Claude"))
        #expect(try await commands.execute(ListTasks(.board()), as: .user) != boardBefore)
        try await commands.execute(UndoChange(entryID: entry.id), as: .user)
        #expect(try await commands.execute(ListTasks(.board()), as: .user) == boardBefore)
    }

    @Test func checklistChangesHaveReadableSummaries() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Plan the trip"), as: .user)
        let task = try await commands.execute(AddChecklistItem(task: "T-1", title: "A"), as: .user)
        _ = try await commands.execute(AddChecklistItem(task: "T-1", title: "B"), as: .user)
        let item = task.checklistItems[0].id
        _ = try await commands.execute(SetChecklistItemDone(task: "T-1", item: item, isDone: true), as: .user)
        _ = try await commands.execute(SetChecklistItemDone(task: "T-1", item: item, isDone: false), as: .user)
        _ = try await commands.execute(EditChecklistItem(task: "T-1", item: item, title: "A2"), as: .user)
        _ = try await commands.execute(MoveChecklistItem(task: "T-1", item: item, position: 1), as: .user)
        _ = try await commands.execute(RemoveChecklistItem(task: "T-1", item: item), as: .user)
        let removal = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        try await commands.execute(UndoChange(entryID: removal.id), as: .user)

        let summaries = try await commands.execute(ListActivityLog(), as: .user).map(\.summary)
        #expect(Array(summaries.prefix(8)) == [
            "Undo: added Checklist item “A2” to Task T-1",
            "Removed Checklist item “A2” from Task T-1",
            "Moved Checklist item “A2” in Task T-1",
            "Changed Checklist item “A2” of Task T-1",
            "Unticked Checklist item “A” of Task T-1",
            "Ticked Checklist item “A” of Task T-1",
            "Added Checklist item “B” to Task T-1",
            "Added Checklist item “A” to Task T-1"
        ])
    }

    @Test func undoingAPromotionBringsTheItemBackButNeverReusesTheTaskKey() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Plan the trip"), as: .user)
        let task = try await commands.execute(AddChecklistItem(task: "T-1", title: "Book flights"), as: .user)
        _ = try await commands.execute(
            PromoteChecklistItem(task: "T-1", item: task.checklistItems[0].id), as: .user
        )
        let promotion = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(promotion.summary == "Promoted Checklist item “Book flights” of Task T-1 to Task T-2")

        try await commands.execute(UndoChange(entryID: promotion.id), as: .user)

        let items = try await commands.execute(GetTask(task: "T-1"), as: .user).task.checklistItems
        #expect(items.map(\.title) == ["Book flights"])
        await #expect(throws: CommandError.notFound("The Task “T-2”")) {
            try await commands.execute(GetTask(task: "T-2"), as: .user)
        }
        #expect(try await commands.execute(CreateTask(title: "Next"), as: .user).key.description == "T-3")
    }

    @Test func theChecklistSurvivesARestart() async throws {
        let store = InMemoryTrackerStore()
        let commands = makeCommandLayer(store: store)
        _ = try await commands.execute(CreateTask(title: "Plan the trip"), as: .user)
        _ = try await commands.execute(AddChecklistItem(task: "T-1", title: "Book flights"), as: .user)

        let restarted = makeCommandLayer(store: store)

        let items = try await restarted.execute(GetTask(task: "T-1"), as: .user).task.checklistItems
        #expect(items.map(\.title) == ["Book flights"])
    }
}
