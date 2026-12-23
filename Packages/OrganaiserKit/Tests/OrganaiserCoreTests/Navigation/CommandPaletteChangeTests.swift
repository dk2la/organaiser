import Foundation
@testable import OrganaiserCore
import Testing

/// What choosing in the command palette does to Tasks, also when they change meanwhile.
@MainActor
struct CommandPaletteChangeTests {
    private let screen = TaskActionsTestbed()
    private var actions: TaskActionsModel { screen.actions }
    private var palette: CommandPaletteModel { actions.palette }

    // MARK: Values

    @Test func anActionThatNeedsAValueGoesOnInThePalette() async throws {
        try await screen.tasks("One", "Two")
        await screen.press(.us(.downArrow))
        await screen.openPalette(typing: "prio")
        await palette.chooseHighlighted()
        #expect(palette.isOpen)
        #expect(palette.isChoosingValue)
        #expect(palette.text.isEmpty)
        #expect(palette.prompt == "Set Priority…")
        #expect(screen.entries == ["No priority", "Urgent", "High", "Medium", "Low"])
        #expect(palette.sections[0].entries[0].isCurrent)
        #expect(actions.menu == nil)  // The one at the row stays away.

        await screen.type("urg")
        await palette.chooseHighlighted()
        await actions.settle()
        #expect(!palette.isOpen)
        #expect(screen.shownTasks.map(\.priority) == [.urgent, nil])
    }

    @Test func severalSelectedTasksChangeInOneStep() async throws {
        try await screen.tasks("One", "Two", "Three")
        try screen.select("One", "Three")
        let before = try await screen.log().count
        await screen.openPalette()
        #expect(palette.context == "2 Tasks")
        #expect(!screen.entries.contains("Open"))
        try await screen.chooseEntry("Set Deadline…")
        #expect(palette.prompt == "Set Deadline of 2 Tasks…")
        await screen.type("tomorrow")
        await palette.chooseHighlighted()
        await actions.settle()
        #expect(screen.shownTasks.map(\.deadline) == [.december(15), nil, .december(15)])
        #expect(try await screen.log().count == before + 1)
    }

    @Test func severalLabelsAreSetWithoutLeavingThePalette() async throws {
        for name in ["Bug", "Idea"] {
            _ = try await screen.bed.commands.execute(CreateLabel(name: name), as: .user)
        }
        try await screen.tasks("One")
        await screen.press(.us(.downArrow))
        await screen.openPalette(typing: "labels")
        try await screen.chooseEntry("Set Labels…")
        try await screen.chooseEntry("Bug")
        #expect(palette.isChoosingValue)
        try await screen.chooseEntry("Idea")
        #expect(palette.sections[0].entries.map(\.isCurrent) == [true, true])
        #expect(screen.shownTasks[0].labelIDs?.count == 2)
    }

    @Test func anActionWithNothingToChooseSaysSo() async throws {
        let project = try await screen.bed.project("Work", "WORK")
        try await screen.bed.commands.execute(CreateEpic(name: "Launch", projectKey: project.key), as: .user)
        try await screen.bed.task("One", in: "WORK")
        try await screen.tasks("Two")
        try screen.select("Two", "One")
        await screen.openPalette()
        try await screen.chooseEntry("Set Epic…")
        #expect(!palette.isOpen)
        #expect(actions.notice == "Only Tasks of the same Project can be in an epic.")
    }

    @Test func theDialogForANewTaskKeepsThePaletteAway() async throws {
        await screen.open(.allTasks)
        await screen.openPalette()
        actions.startNewTask()  // The + button of the window.
        #expect(!palette.isOpen)
        actions.perform(.commandPalette)
        #expect(!palette.isOpen)
    }

    @Test func goingBackFromAValueKeepsWhatWasTyped() async throws {
        try await screen.tasks("One")
        await screen.press(.us(.downArrow))
        await screen.openPalette(typing: "set")
        try await screen.chooseEntry("Set Deadline…")
        palette.text = "fri"
        #expect(!palette.deleteBackward())  // The field takes it.
        palette.goBack()
        #expect(palette.isOpen)
        #expect(!palette.isChoosingValue)
        #expect(palette.text == "set")
        #expect(screen.highlightedEntry == "Set Deadline…")

        await palette.chooseHighlighted()
        #expect(palette.deleteBackward())  // In an empty field.
        #expect(palette.text == "set")
        #expect(!palette.deleteBackward())
        palette.goBack()
        #expect(!palette.isOpen)
    }

    @Test func onAPageTheActionsAreForItsTask() async throws {
        try await screen.tasks("One", "Two")
        let task = try screen.row("Two").task
        screen.navigator.open(task: task)
        let page = TaskPageModel(commands: screen.bed.commands, taskID: task)
        actions.page = page
        await page.refresh()
        await screen.openPalette()
        #expect(palette.context == "T-2 Two")
        #expect(palette.sections[0].entries.map(\.title) == [
            "Change Status…", "Set Priority…", "Set Labels…", "Set Agent…", "Move to Project…", "Set Planned Date…",
            "Set Deadline…", "Set Parent Task…", "Mark as Blocked by…", "Mark as Blocking…", "Mark as Related to…",
            "Mark as Duplicate of…", "Add Subtask", "Copy Branch Name", "Move to Trash"
        ])
        try await screen.chooseEntry("Set Priority…")
        try await screen.chooseEntry("High")
        #expect(page.details?.task.priority == .high)
        #expect(page.openMenu == nil)
    }

    // MARK: Actions

    @Test func otherActionsRunOnTheTasksAndCloseThePalette() async throws {
        try await screen.tasks("One", "Two", "Three")
        try screen.select("One", "Two")
        await screen.openPalette(typing: "trash")
        try await screen.chooseEntry("Move to Trash")
        #expect(!palette.isOpen)
        #expect(screen.shownTasks.map(\.title) == ["Three"])
    }

    @Test func theKeyOpensAndClosesIt() async throws {
        try await screen.tasks("One")
        await screen.press(.us(.downArrow), .us("s"))
        #expect(actions.menu != nil)
        await screen.openPalette()
        #expect(palette.isOpen)
        #expect(actions.menu == nil)
        actions.perform(.commandPalette)
        #expect(!palette.isOpen)
        await screen.openPalette()
        #expect(palette.text.isEmpty)
    }

    @Test func keysDoNotReachTheTasksUnderThePalette() async throws {
        try await screen.tasks("One", "Two")
        await screen.press(.us(.downArrow))
        await screen.openPalette()
        #expect(await screen.press(.us("x")))
        #expect(screen.selected.isEmpty)
        actions.point(at: try screen.row("Two"))
        #expect(screen.highlighted == "One")
        #expect(await screen.press(.us(.escape)))
        #expect(!palette.isOpen)
        #expect(await screen.press(.us("x")))
        #expect(screen.selected == ["One"])
    }

    // MARK: Meanwhile

    @Test func anActionNeverMovesOnToAnotherTaskWhenItsOwnIsGone() async throws {
        try await screen.tasks("One", "Two")
        await screen.press(.us(.downArrow))
        await screen.openPalette(typing: "trash")
        #expect(screen.entries == ["Trash", "Move to Trash"])
        _ = try await screen.bed.commands.execute(DeleteTask(task: "T-1"), as: .user)
        await screen.tracker.refresh()
        actions.update()
        #expect(screen.highlighted == "Two")
        #expect(screen.entries == ["Trash"])
        #expect(palette.context == nil)
        #expect(palette.notice == "The Task is no longer here.")
    }

    @Test func aValueStepEndsWhenItsTaskIsGone() async throws {
        try await screen.tasks("One", "Two")
        await screen.press(.us(.downArrow))
        await screen.openPalette()
        try await screen.chooseEntry("Set Priority…")
        _ = try await screen.bed.commands.execute(DeleteTask(task: "T-1"), as: .user)
        await screen.tracker.refresh()
        actions.update()
        #expect(!palette.isChoosingValue)
        #expect(palette.notice != nil)
        palette.goBack()
        #expect(!palette.isOpen)
        #expect(screen.shownTasks.map(\.priority) == [nil])
    }

    @Test func theTasksThatAreLeftOfSeveralStillChange() async throws {
        try await screen.tasks("One", "Two", "Three")
        try screen.select("One", "Two")
        await screen.openPalette()
        try await screen.chooseEntry("Set Priority…")
        _ = try await screen.bed.commands.execute(DeleteTask(task: "T-1"), as: .user)
        await screen.tracker.refresh()
        actions.update()
        #expect(palette.context == "1 Task")
        try await screen.chooseEntry("High")
        #expect(screen.shownTasks.map(\.priority) == [.high, nil])
        #expect(screen.tracker.errorMessage == nil)
    }

    @Test func foundTasksFollowChanges() async throws {
        try await screen.tasks("Plan")
        await screen.openPalette(typing: "plan")
        #expect(screen.entries == ["Plan"])
        _ = try await screen.bed.commands.execute(EditTask(task: "T-1", title: "Plan B"), as: .user)
        palette.search()
        await palette.settle()
        #expect(screen.entries == ["Plan B"])
    }
}

/// The palette, driven the way the Mac window drives it.
extension TaskActionsTestbed {
    var palette: CommandPaletteModel { actions.palette }

    func tasks(_ titles: String...) async throws {
        for title in titles { try await bed.task(title) }
        await open(.allTasks)
    }

    func openPalette(typing text: String = "") async {
        actions.perform(.commandPalette)
        await type(text)
    }

    func type(_ text: String) async {
        palette.text = text
        await palette.settle()
    }

    /// The titles of the entries.
    var entries: [String] { palette.sections.flatMap(\.entries).map(\.title) }

    var highlightedEntry: String? {
        palette.sections.flatMap(\.entries).first { $0.id == palette.highlightedID }?.title
    }

    func chooseEntry(_ title: String) async throws {
        await palette.choose(try #require(palette.sections.flatMap(\.entries).first { $0.title == title }).id)
        await actions.settle()
    }

    var shownTasks: [OrganaiserCore.Task] { tracker.groups.flatMap(\.tasks) }
}
