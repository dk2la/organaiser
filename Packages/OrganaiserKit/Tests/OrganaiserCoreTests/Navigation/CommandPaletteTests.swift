import Foundation
@testable import OrganaiserCore
import Testing

/// The command palette: what it offers and finds, and what choosing does.
@MainActor
struct CommandPaletteTests {
    private let screen = TaskActionsTestbed()
    private var actions: TaskActionsModel { screen.actions }
    private var palette: CommandPaletteModel { actions.palette }

    /// Each section with the titles of its entries.
    private var outline: [String] {
        palette.sections.map { "\($0.title ?? "-"): " + $0.entries.map(\.title).joined(separator: ", ") }
    }

    // MARK: Empty

    @Test func nothingTypedShowsWhatCanBeDoneWithTheHighlightedTaskFirst() async throws {
        _ = try await screen.bed.project("Work", "WORK")
        try await screen.tasks("One")
        await screen.press(.us(.downArrow))
        await screen.openPalette()
        #expect(palette.context == "T-1 One")
        #expect(outline == [
            "This Task: Open, Peek, Change Status…, Set Priority…, Set Labels…, Set Agent…, Move to Project…, "
                + "Set Planned Date…, Set Deadline…, Set Parent Task…, Mark as Blocked by…, Mark as Blocking…, "
                + "Mark as Related to…, Mark as Duplicate of…, Add Subtask, "
                + "Move Up, Move Down, Move to Top, Move to Bottom, Copy Branch Name, Move to Trash",
            "Create: New Note, New Event, New Task, New Project, Quick entry",
            "Go to: Notes, Calendar, Tracker, Go to Today, Capture, Activity log, Trash, Keyboard shortcuts",
            "Saved Views: Save as View",
            "General: Switch Between List and Board, Filter…, Display Options, Search, Undo, Settings…",
            "Select: Select All",
            "Projects: Work",
            "Views: All Tasks, No Project"
        ])
        #expect(screen.highlightedEntry == "Open")
    }

    @Test func withoutAHighlightedTaskThereAreNoActionsForTasks() async throws {
        try await screen.tasks("One")
        await screen.openPalette()
        #expect(palette.context == nil)
        #expect(!screen.entries.contains("Set Priority…"))
        await screen.type("priority")
        #expect(screen.entries.isEmpty)
    }

    @Test func inAnotherAreaTheTasksOfTheTrackerAreOutOfReach() async throws {
        try await screen.tasks("One")
        await screen.press(.us(.downArrow))
        screen.navigator.show(.calendar)
        await screen.openPalette()
        #expect(palette.context == nil)
        #expect(!screen.entries.contains("Move to Trash"))
        #expect(!screen.entries.contains("Select All"))
    }

    @Test func entriesShowTheirShortcuts() async throws {
        try await screen.tasks("One")
        await screen.press(.us(.downArrow))
        await screen.openPalette()
        let entries = palette.sections.flatMap(\.entries)
        #expect(entries.first { $0.title == "Set Priority…" }?.keys == "P")
        #expect(entries.first { $0.title == "Go to Today" }?.keys == "G then M")
        // A key that creates something else here is of no use.
        #expect(entries.first { $0.title == "New Task" }?.keys == "C")
        #expect(entries.first { $0.title == "New Note" }?.keys == "⇧⌘N")
        screen.navigator.show(.notes)
        #expect(palette.sections.flatMap(\.entries).first { $0.title == "New Note" }?.keys == "C")
    }

    @Test func severalSelectedTasksAreCountedAboveTheirActions() async throws {
        try await screen.tasks("One", "Two")
        try screen.select("One", "Two")
        await screen.openPalette()
        #expect(palette.sections.first?.title == "2 Tasks")
    }

    // MARK: Finding

    @Test func aTaskKeyComesFirstThenActionsTasksProjectsAndViews() async throws {
        _ = try await screen.bed.project("T-1 Move", "MOVE")
        try await screen.tasks("First", "Mention of T-1 move")
        await screen.openPalette(typing: "t-1")
        #expect(outline == ["Task key: First", "Tasks: Mention of T-1 move", "Projects: T-1 Move"])
        #expect(screen.highlightedEntry == "First")
        #expect(palette.sections.first?.entries.first?.detail == "T-1")

        await screen.press(.us(.escape))
        await screen.press(.us(.downArrow))
        await screen.openPalette(typing: "move")
        #expect(outline == [
            "This Task: Move to Project…, Move Up, Move Down, Move to Top, Move to Bottom, Move to Trash",
            "Tasks: Mention of T-1 move", "Projects: T-1 Move"
        ])
    }

    @Test func anEarlierKeyOpensTheTask() async throws {
        _ = try await screen.bed.project("Organaiser", "ORG")
        let id = try await screen.bed.task("Moved")
        _ = try await screen.bed.commands.execute(MoveTaskToProject(task: "T-1", projectKey: "ORG"), as: .user)
        await screen.open(.allTasks)
        await screen.openPalette(typing: "T-1")
        await palette.chooseHighlighted()
        #expect(!palette.isOpen)
        #expect(screen.navigator.openTask?.uuidString == id)
    }

    @Test func aTaskOpensOverTheAreaTheUserIsIn() async throws {
        try await screen.tasks("One")
        screen.navigator.show(.notes)
        await screen.openPalette(typing: "one")
        await palette.chooseHighlighted()
        #expect(screen.navigator.selectedArea == .notes)
        #expect(screen.navigator.openTask != nil)
    }

    @Test func returnChoosesForAllOfTheTypedText() async throws {
        try await screen.tasks("Alpha", "Beta")
        actions.perform(.commandPalette)
        palette.text = "alp"
        palette.text = "beta"
        await palette.chooseHighlighted()
        #expect(screen.navigator.openTask == screen.shownTasks.first { $0.title == "Beta" }?.id)
    }

    @Test func actionsAreFoundByOtherWordsAndWithTheRussianLayout() async throws {
        try await screen.tasks("One")
        await screen.press(.us(.downArrow))
        await screen.openPalette(typing: "delete")
        #expect(screen.entries == ["Move to Trash"])
        await screen.type("due")
        #expect(screen.entries == ["Set Deadline…"])
        await screen.type("ыефегы")
        #expect(screen.entries == ["Change Status…"])
        await screen.type("a")
        #expect(!screen.entries.contains("Search"))  // Only at the start of a word.
    }

    @Test func theActionWithTheTypedKeyComesFirst() async throws {
        try await screen.tasks("One")
        await screen.press(.us(.downArrow))
        await screen.openPalette(typing: "s")
        #expect(screen.highlightedEntry == "Change Status…")
        #expect(screen.entries.filter { $0 == "Change Status…" }.count == 1)
        await screen.type("S ")
        #expect(screen.highlightedEntry == "Change Status…")
        await screen.type("ы")  // The same key with the Russian layout.
        #expect(screen.highlightedEntry == "Change Status…")
        await screen.type("c")  // Also when no word of its name begins with it.
        #expect(screen.highlightedEntry == "New Task")
        await screen.type("d")  // Not Set Deadline…, which needs Shift.
        #expect(screen.highlightedEntry == "Set Planned Date…")
        await screen.type("se")
        #expect(screen.highlightedEntry == "Set Priority…")
    }

    @Test func aKeyFindsNoActionThatIsNotOffered() async throws {
        try await screen.tasks("One")
        await screen.openPalette(typing: "s")
        #expect(!screen.entries.contains("Change Status…"))
    }

    @Test func projectsAndSavedViewsOpen() async throws {
        let work = try await screen.bed.project("Office", "WORK")
        try await screen.tasks("One")
        await screen.tracker.saveView(named: "Mine")
        screen.navigator.show(.calendar)
        await screen.openPalette(typing: "work")
        #expect(outline == ["Projects: Office"])
        #expect(palette.sections[0].entries[0].detail == "WORK")
        await palette.chooseHighlighted()
        #expect(screen.tracker.view == .project(work.id))
        #expect(screen.navigator.selectedArea == .tracker)

        await screen.openPalette(typing: "mine")
        #expect(outline == ["Views: Mine"])
        await palette.chooseHighlighted()
        #expect(screen.tracker.view == .saved(try #require(screen.tracker.savedViews.first).id))
    }

    @Test func areasAndNewItemsAreReachedFromAnywhere() async throws {
        await screen.open(.allTasks)
        await screen.openPalette(typing: "note")
        #expect(screen.entries == ["New Note", "Quick entry", "Notes"])
        try await screen.chooseEntry("New Note")
        #expect(screen.navigator.request == .newNote)
        await screen.openPalette(typing: "trash")
        await palette.chooseHighlighted()
        #expect(screen.navigator.selectedArea == .trash)
    }

    @Test func theArrowsMoveThroughAllSectionsAndTypingStartsAtTheTop() async throws {
        try await screen.tasks("New idea")
        await screen.openPalette(typing: "new")
        #expect(screen.entries == ["New Note", "New Event", "New Task", "New Project", "New idea"])
        palette.moveHighlight(by: 4)
        #expect(screen.highlightedEntry == "New idea")
        palette.moveHighlight(by: 1)  // After the last one comes the first.
        #expect(screen.highlightedEntry == "New Note")
        palette.moveHighlight(by: -1)
        #expect(screen.highlightedEntry == "New idea")
        await screen.type("new n")
        #expect(screen.highlightedEntry == "New Note")
    }

    // MARK: The right-click menu

    @Test func aRightClickOffersTheSameActions() async throws {
        try await screen.tasks("One", "Two", "Three")
        try screen.select("One", "Two")
        #expect(actions.taskActions(on: try screen.row("Three")) == [
            [.openTask, .peek],
            [.changeStatus, .setPriority, .setLabels, .setAgent, .moveToProject, .setPlannedDate, .setDeadline],
            [.setParent, .setBlockedBy, .setBlocks, .setRelated, .setDuplicateOf, .addSubtask],
            [.moveUp, .moveDown, .moveToTop, .moveToBottom], [.copyBranchName], [.moveToTrash]
        ])
        #expect(actions.taskActions(on: try screen.row("One")).first?.first == .changeStatus)
        await screen.openPalette()
        #expect(palette.sections[0].entries.compactMap(\.action)
            == actions.taskActions(on: try screen.row("One")).flatMap(\.self))
    }

    @Test func peekingFromTheMenuOfARowShowsThatTask() async throws {
        try await screen.tasks("One", "Two")
        await screen.press(.us(.downArrow))
        actions.perform(.peek, on: try screen.row("Two"))
        #expect(actions.peekedTask == (try screen.row("Two").task))
    }

    @Test func theTaskMenuOffersWhatTheKeysDoWhereTheUserIs() async throws {
        try await screen.tasks("One")
        #expect(actions.isForHere(.moveUp))
        screen.navigator.open(task: try screen.row("One").task)
        #expect(!actions.isForHere(.moveUp))
        #expect(actions.isForHere(.setPriority))
        screen.navigator.show(.calendar)
        #expect(!actions.isForHere(.setPriority))
    }

    @Test func anActionFromAnotherMenuClosesThePalette() async throws {
        await screen.open(.allTasks)
        await screen.openPalette()
        actions.perform(.newNote)
        #expect(!palette.isOpen)
    }

    @Test func theQuestionMarkShowsTheShortcuts() async throws {
        await screen.open(.allTasks)
        #expect(await screen.press(PressedKey(keyCode: 44, character: "/", typed: "?", modifiers: [.shift])))
        #expect(actions.overlay == .shortcuts)
        // The keys behind it do nothing until it is closed, also when a text had the keyboard before.
        #expect(actions.press(.us("q"), target: .text, at: 1))
        #expect(actions.overlay == .shortcuts)
        #expect(actions.press(.us(.escape), target: .text, at: 2))
        #expect(actions.overlay == nil)
    }
}
