import Foundation
@testable import OrganaiserCore
import Testing

/// Highlight, selection, peek and opening on the list and board.
@MainActor
struct TaskActionsTests {
    private let screen = TaskActionsTestbed()
    private var actions: TaskActionsModel { screen.actions }

    private func threeTasks() async throws {
        for title in ["One", "Two", "Three"] { try await screen.bed.task(title) }
        await screen.open(.allTasks)
    }

    @Test func theArrowsAndLettersMoveTheHighlight() async throws {
        try await threeTasks()
        await screen.press(.us(.downArrow), .us("j"), .us(.downArrow))
        #expect(screen.highlighted == "Three")
        await screen.press(.us(.upArrow))
        #expect(screen.highlighted == "Two")
    }

    @Test func returnOpensTheHighlightedTaskAndEscapeGoesBackToIt() async throws {
        try await threeTasks()
        await screen.press(.us(.downArrow), .us(.downArrow), .us(.return))
        #expect(screen.navigator.openTask == (try screen.row("Two").task))
        await screen.press(.us(.escape))
        #expect(screen.navigator.openTask == nil)
        #expect(screen.highlighted == "Two")
    }

    @Test func aClickOpensAndHighlightsWhileModifiersSelect() async throws {
        try await threeTasks()
        actions.click(try screen.row("One"), modifiers: [.command])
        actions.click(try screen.row("Three"), modifiers: [.shift])
        #expect(screen.selected == ["One", "Two", "Three"])
        actions.click(try screen.row("Two"), modifiers: [.command])
        #expect(screen.selected == ["One", "Three"])
        #expect(screen.navigator.openTask == nil)
        actions.click(try screen.row("Two"))
        #expect(screen.navigator.openTask == (try screen.row("Two").task))
        #expect(screen.highlighted == "Two")
    }

    @Test func thePointerMovesTheHighlightButNeverScrolls() async throws {
        try await threeTasks()
        await screen.press(.us(.downArrow))
        let reveal = actions.reveal
        actions.point(at: try screen.row("Three"))
        #expect(screen.highlighted == "Three")
        #expect(actions.reveal == reveal)
        await screen.press(.us(.upArrow))
        #expect(screen.highlighted == "Two")
        #expect(actions.reveal != reveal)
    }

    @Test func escapeClosesThePeekThenClearsTheSelectionThenDoesNothing() async throws {
        try await threeTasks()
        await screen.press(.us(.downArrow), .us("x"), .us(.space))
        #expect(actions.peekedTask == (try screen.row("One").task))
        await screen.press(.us(.escape))
        #expect(actions.peekedTask == nil)
        #expect(screen.selected == ["One"])
        #expect(await screen.press(.us(.escape)))
        #expect(screen.selected.isEmpty)
        // Goes on to the window, which may leave full screen with it.
        #expect(await !screen.press(.us(.escape)))
    }

    @Test func thePeekFollowsTheArrowsAndSpaceClosesIt() async throws {
        try await threeTasks()
        await screen.press(.us(.space))
        #expect(actions.peekedTask == nil)  // Nothing highlighted yet.
        await screen.press(.us(.downArrow), .us(.space), .us(.downArrow))
        #expect(actions.peekedTask == (try screen.row("Two").task))
        await screen.press(.us(.space))
        #expect(actions.peekedTask == nil)
    }

    @Test func selectingAllAndExtendingWorkFromTheKeyboard() async throws {
        try await threeTasks()
        await screen.press(.us("a", [.command]))
        #expect(screen.selected == ["One", "Two", "Three"])
        await screen.press(.us(.escape), .us(.downArrow), .us(.downArrow, [.shift]))
        #expect(screen.selected == ["One", "Two"])
    }

    @Test func onABoardTheArrowsGoToOtherColumns() async throws {
        let work = try await screen.bed.project("Work", "WORK")
        try await screen.bed.task("Idea", in: "WORK")
        try await screen.bed.task("Doing", in: "WORK", category: .started)
        await screen.open(.project(work.id), as: .board)
        await screen.press(.us(.downArrow), .us(.rightArrow))
        #expect(screen.highlighted == "Doing")
        #expect(actions.reveal?.group == (try screen.row("Doing").group))
    }

    @Test func anotherLayoutKeepsTheSelectionAndAnotherViewDropsIt() async throws {
        try await threeTasks()
        await screen.press(.us(.downArrow), .us("x"))
        screen.tracker.switchLayout()
        actions.update()  // The board has no Tasks yet.
        await screen.tracker.refresh()
        actions.update()
        #expect(screen.selected == ["One"])
        #expect(actions.selection.layout == .board)
        await screen.open(.withoutProject)
        #expect(screen.selected.isEmpty)
        #expect(screen.highlighted == nil)
    }

    @Test func theSearchResultsWorkLikeAList() async throws {
        try await threeTasks()
        await screen.press(.us("/"))
        #expect(screen.navigator.take(.searchTasks))
        screen.tracker.search.text = "t"
        await screen.tracker.search.search()
        actions.enterSearchResults()
        let first = try #require(screen.highlighted)
        #expect(first != "One")
        await screen.press(.us("p"))
        try await screen.choose("High")
        #expect(screen.tracker.search.results.first { $0.task.title == first }?.task.priority == .high)
        await screen.press(.us(.upArrow, [.option]))
        #expect(actions.notice != nil)
        await screen.press(.us(.escape))
        #expect(!screen.tracker.search.isSearching)
    }

    @Test func gThenMOpensTodayFromAnyArea() async throws {
        await screen.open(.allTasks)
        screen.navigator.show(.notes)
        await screen.press(.us("g"), .us("m"))
        #expect(screen.navigator.selectedArea == .tracker)
        #expect(screen.tracker.view == .today)
    }

    @Test func cOpensTheDialogForANewTaskWhichThenHasEveryKey() async throws {
        let work = try await screen.bed.project("Work", "WORK")
        try await screen.bed.task("One", in: "WORK")
        await screen.open(.project(work.id))
        await screen.press(.us(.downArrow), .us("c"))
        let dialog = try #require(actions.newTask)
        await dialog.fit()
        #expect(dialog.values?.project == work)

        #expect(await !screen.press(.us("p")))
        #expect(await !screen.press(.us(.escape)))
        #expect(actions.menu == nil)
        #expect(screen.highlighted == "One")
        actions.startNewTask()
        #expect(actions.newTask === dialog)
        actions.newTask = nil
        await screen.press(.us("p"))
        #expect(actions.menu != nil)
    }

    @Test func aNewTaskIsFilledInFromItsGroupAndOutsideTheTrackerFromNothing() async throws {
        try await screen.bed.task("Pay rent", deadline: .december(14))
        await screen.open(.today)
        actions.startNewTask(in: try #require(screen.tracker.groups.first { $0.name == "Due today" }))
        let dialog = try #require(actions.newTask)
        await dialog.fit()
        #expect(dialog.values?.deadline == .december(14))
        #expect(dialog.values?.plannedDate == nil)
        actions.newTask = nil

        screen.navigator.show(.calendar)
        actions.startNewTask()
        #expect(screen.navigator.selectedArea == .calendar)
        await actions.newTask?.fit()
        #expect(actions.newTask?.values?.plannedDate == nil)
    }

    @Test func textLeftInTheDialogIsThereTheNextTime() async throws {
        await screen.open(.allTasks)
        actions.startNewTask()
        actions.newTask?.title = "Buy milk"
        actions.newTask?.leave()
        actions.newTask = nil
        actions.startNewTask()
        #expect(actions.newTask?.title == "Buy milk")
    }

    @Test func onlyTheColumnOfTheHighlightScrollsAndOnlyOnce() async throws {
        let work = try await screen.bed.project("Work", "WORK")
        try await screen.bed.task("Idea", in: "WORK")
        try await screen.bed.task("Doing", in: "WORK", category: .started)
        await screen.open(.project(work.id), as: .board)
        await screen.press(.us(.downArrow), .us(.rightArrow))
        #expect(actions.takeReveal(in: try screen.row("Idea").group) == nil)
        #expect(actions.takeReveal(in: try screen.row("Doing").group) == .start)
        #expect(actions.takeReveal(in: try screen.row("Doing").group) == nil)
    }

    @Test func theHighlightIsRevealedWithRowsBeyondIt() async throws {
        for number in 1...6 { try await screen.bed.task("\(number)") }
        await screen.open(.allTasks)
        await screen.press(.us(.downArrow), .us(.downArrow))
        #expect(actions.reveal?.target == .row(try screen.row("3")))
        await screen.press(.us(.downArrow), .us(.downArrow), .us(.downArrow), .us(.downArrow))
        #expect(actions.reveal?.target == .row(try screen.row("6")))
        await screen.press(.us(.upArrow))
        #expect(actions.reveal?.target == .row(try screen.row("3")))
        await screen.press(.us(.upArrow), .us(.upArrow), .us(.upArrow))
        #expect(actions.reveal?.target == .start)
    }
}
