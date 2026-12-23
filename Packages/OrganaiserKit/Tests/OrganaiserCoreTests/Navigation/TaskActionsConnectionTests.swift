import Foundation
@testable import OrganaiserCore
import Testing

/// Subtasks and Relations from the keyboard, over the list and on a page.
@MainActor
struct TaskActionsConnectionTests {
    private let screen = TaskActionsTestbed()
    private var actions: TaskActionsModel { screen.actions }

    private func tasks(_ titles: String...) async throws {
        for title in titles { try await screen.bed.task(title) }
        await screen.open(.allTasks)
    }

    private func details(_ key: String) async throws -> TaskDetails {
        try await screen.bed.commands.execute(GetTask(task: key), as: .user)
    }

    /// The Relations of a Task in words, e.g. "blocked by T-3".
    private func relations(_ key: String) async throws -> [String] {
        try await details(key).relations.map { "\($0.kind.name) \($0.key)" }.sorted()
    }

    @Test func theKeysRelateTheSelectedTasksToAnotherOneInOneChange() async throws {
        try await tasks("One", "Two", "Three")
        try screen.select("One", "Two")
        await screen.press(.us("m"), .us("b"))
        let menu = try #require(actions.menu?.content)
        await menu.settle()
        // Not the Tasks themselves.
        #expect(menu.entries.map(\.name) == ["Three"])
        try await screen.choose("Three")
        #expect(actions.menu == nil)
        #expect(try await relations("T-1") == ["blocked by T-3"])
        #expect(try await relations("T-3") == ["blocks T-1", "blocks T-2"])

        await screen.press(.us("z", [.command]))
        #expect(try await relations("T-3").isEmpty)
    }

    @Test func tasksMadeAtTheSameMomentAreOfferedInTheOrderOfTheirKeys() async throws {
        let titles = (1...12).map { "Task \($0)" }
        _ = try await screen.bed.commands.execute(CreateTasks(titles.map { NewTask(title: $0) }), as: .user)
        let offered = try await screen.bed.commands.execute(FindTasksToLink(text: "", tasks: []), as: .user)
        #expect(offered.map(\.title) == titles)
    }

    @Test(arguments: [("x", "blocks T-2"), ("r", "related to T-2"), ("m", "duplicate of T-2")] as [(Character, String)])
    func theSecondKeyDecidesTheKind(key: Character, relation: String) async throws {
        try await tasks("One", "Two")
        try screen.select("One")
        await screen.press(.us("m"), .us(USKey(extendedGraphemeClusterLiteral: key)))
        actions.menu?.content.text = "t-2"
        try await screen.choose("Two")
        #expect(try await relations("T-1") == [relation])
    }

    @Test func aTaskGetsAParentAndLeavesIt() async throws {
        try await tasks("One", "Two")
        try screen.select("One")
        await screen.press(.us("p", [.shift, .command]))
        #expect(actions.menu?.content.entries.contains { $0.choice == .task(nil) } == false)
        try await screen.choose("Two")
        #expect(try await details("T-1").parent?.title == "Two")
        await screen.press(.us("p", [.shift, .command]))
        try await screen.choose("Remove from Parent")
        #expect(try await details("T-1").parent == nil)
    }

    @Test func aSubtaskIsWrittenInTheDialogOverTheList() async throws {
        try await tasks("One", "Two")
        try screen.select("One", "Two")
        await screen.press(.us("o", [.shift, .command]))
        #expect(actions.newTask == nil)
        #expect(actions.notice != nil)
        _ = actions.selection.clearSelection()
        let row = try screen.row("One")
        actions.selection.highlight(row.task, in: row.group)
        await screen.press(.us("o", [.shift, .command]))
        let dialog = try #require(actions.newTask)
        await dialog.fit()
        #expect(dialog.form?.parent?.title == "One")
    }

    @Test func onAPageTheKeysAreForItsTask() async throws {
        try await tasks("One", "Two")
        let id = try screen.row("One").task
        let page = TaskPageModel(commands: screen.bed.commands, taskID: id)
        await page.refresh()
        screen.navigator.selectedArea = .tracker
        screen.navigator.open(task: id)
        actions.page = page

        await screen.press(.us("m"), .us("b"))
        #expect(page.openMenu == .connection(.blockedBy))
        #expect(page.isAtAddControl(.connection(.blockedBy)))
        let menu = try #require(page.menuContent)
        await page.choose(try #require(await menu.chooseHighlighted()))
        #expect(page.openMenu == nil)
        #expect(page.relations.map(\.kind) == [.blockedBy])

        // Also while the user types in another field.
        #expect(actions.press(.us("o", [.shift, .command]), target: .text, at: 0))
        #expect(page.isAddingSubtask)
        #expect(!actions.press(.us("p", [.shift, .command]), target: .text, at: 0))
    }

    @Test func addLeadsToSubtasksRelationsAndTheParent() async throws {
        try await tasks("One", "Two")
        let page = TaskPageModel(commands: screen.bed.commands, taskID: try screen.row("One").task)
        await page.refresh()
        page.openMenu = .add
        page.menuContent?.text = "blocked"
        await page.choose(try #require(await page.menuContent?.chooseHighlighted()))
        #expect(page.openMenu == .relations)
        await page.choose(.connection(.duplicateOf))
        #expect(page.openMenu == .connection(.duplicateOf))
        page.openMenu = .add
        await page.choose(.subtask)
        #expect(page.openMenu == nil && page.isAddingSubtask)
    }

    // MARK: From the command palette

    @Test func thePaletteLeadsToTheTasksToLinkTo() async throws {
        try await tasks("One", "Two")
        try screen.select("One")
        await screen.openPalette(typing: "blocked")
        try await screen.chooseEntry("Mark as Blocked by…")
        #expect(!actions.palette.isOpen)
        try await screen.choose("Two")
        #expect(try await relations("T-1") == ["blocked by T-2"])
    }

    @Test(arguments: [false, true])
    func thePaletteMakesALabel(isOnPage: Bool) async throws {
        try await tasks("One")
        try screen.select("One")
        let page = TaskPageModel(commands: screen.bed.commands, taskID: try screen.row("One").task)
        if isOnPage {
            await page.refresh()
            screen.navigator.selectedArea = .tracker
            screen.navigator.open(task: page.taskID)
            actions.page = page
        }
        await screen.openPalette()
        try await screen.chooseEntry("Set Labels…")
        await screen.type("Idea")
        try await screen.chooseEntry("Create “Idea”")
        #expect(actions.palette.isOpen)
        #expect(try await details("T-1").labels.map(\.name) == ["Idea"])
        #expect(screen.entries == ["Idea"])
    }
}
