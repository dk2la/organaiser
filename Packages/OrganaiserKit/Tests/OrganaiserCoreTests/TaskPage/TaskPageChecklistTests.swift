import Foundation
import OrganaiserCore
import Testing

/// The Checklist items on the open Task, edited in place.
@MainActor
struct TaskPageChecklistTests {
    /// A page of a Task with these Checklist items.
    private func page(_ items: String...) async throws -> TaskPageTestbed {
        let page = try await TaskPageTestbed()
        for item in items {
            _ = try await page.commands.execute(
                AddChecklistItem(task: page.id.uuidString, title: item), as: .agent(name: "Claude"))
        }
        await page.model.refresh()
        return page
    }

    private func titles(_ page: TaskPageTestbed) async throws -> [String] {
        try await page.stored().checklistItems.map(\.title)
    }

    @Test func itemsAreAddedOneAfterAnother() async throws {
        let page = try await page()
        page.model.newItem = "Eggs"
        await page.model.addItem()
        page.model.newItem = "Flour"
        await page.model.addItem()
        await page.model.addItem()

        #expect(page.model.newItem.isEmpty)
        #expect(page.model.checklist.map(\.title) == ["Eggs", "Flour"])
        #expect(try await page.changes() == ["add_checklist_item", "add_checklist_item"])
    }

    @Test func anItemThatCouldNotBeAddedStaysInTheField() async throws {
        let page = try await page()
        await page.store.failNextApply(with: CocoaError(.fileWriteOutOfSpace))
        page.model.newItem = "Eggs"
        await page.model.addItem()

        #expect(page.model.newItem == "Eggs")
        #expect(page.model.errorMessage != nil)
    }

    @Test func anItemIsSavedWhenItsFieldIsLeft() async throws {
        let page = try await page("Eggs", "Flour")
        let item = page.model.checklist[0]

        page.model.setText("Ten eg", of: item.id)
        page.model.setText("Ten eggs", of: item.id)
        #expect(page.model.text(of: item.id) == "Ten eggs")
        #expect(try await titles(page) == ["Eggs", "Flour"])
        await page.model.saveItem(item.id)

        #expect(try await titles(page) == ["Ten eggs", "Flour"])
        #expect(try await page.changes() == ["edit_checklist_item"])
    }

    @Test func anEmptiedItemGoesBackToItsText() async throws {
        let page = try await page("Eggs")
        let item = page.model.checklist[0].id
        page.model.setText(" ", of: item)
        await page.model.saveItem(item)
        #expect(page.model.text(of: item) == "Eggs")
        #expect(try await page.changes().isEmpty)
    }

    @Test func aChangeFromElsewhereKeepsTheItemBeingTyped() async throws {
        let page = try await page("Eggs", "Flour")
        let (eggs, flour) = (page.model.checklist[0].id, page.model.checklist[1].id)
        page.model.setText("Ten eggs", of: eggs)

        for (item, title) in [(eggs, "Six eggs"), (flour, "Rye flour")] {
            _ = try await page.commands.execute(
                EditChecklistItem(task: page.id.uuidString, item: item, title: title), as: .agent(name: "Claude"))
        }
        await page.model.refresh()

        #expect(page.model.text(of: eggs) == "Ten eggs")
        #expect(page.model.text(of: flour) == "Rye flour")
    }

    @Test func itemsAreTickedMovedAndRemoved() async throws {
        let page = try await page("Eggs", "Flour", "Sugar")
        let items = page.model.checklist.map(\.id)

        await page.model.setDone(items[1], true)
        #expect(page.model.checklist.map(\.isDone) == [false, true, false])
        await page.model.moveItem(items[2], by: -2)
        #expect(page.model.checklist.map(\.title) == ["Sugar", "Eggs", "Flour"])
        #expect(!page.model.canMoveItem(items[2], by: -1))
        await page.model.moveItem(items[2], by: -1)
        await page.model.removeItem(items[0])
        #expect(page.model.checklist.map(\.title) == ["Sugar", "Flour"])
        #expect(try await page.changes() == [
            "set_checklist_item_done", "move_checklist_item", "remove_checklist_item"
        ])
    }

    @Test func aPromotedItemBecomesATaskWithWhatWasTyped() async throws {
        let page = try await page("Eggs")
        let item = page.model.checklist[0].id
        page.model.setText("Buy eggs", of: item)
        await page.model.promoteItem(item)

        #expect(page.model.checklist.isEmpty)
        let promoted = try #require(page.model.promotedTask)
        #expect(promoted.title == "Buy eggs")
        #expect(promoted.key.description == "T-2")
    }

    @Test func unfinishedItemsAreSavedAsThePageCloses() async throws {
        let page = try await page("Eggs")
        page.model.setText("Ten eggs", of: page.model.checklist[0].id)
        page.model.newItem = "Flour"
        #expect(page.model.unsavedCommands.count == 2)

        await page.model.saveTexts()

        #expect(try await titles(page) == ["Ten eggs", "Flour"])
        #expect(page.model.unsavedCommands.isEmpty)
    }
}
