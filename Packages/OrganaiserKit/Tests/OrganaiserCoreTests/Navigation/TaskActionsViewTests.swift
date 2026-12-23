import Foundation
@testable import OrganaiserCore
import Testing

/// Filtering and arranging the list and board with the keyboard, and working on Tasks in divided groups.
@MainActor
struct TaskActionsViewTests {
    private let screen = TaskActionsTestbed()
    private var actions: TaskActionsModel { screen.actions }
    private var options: ViewOptionsModel { screen.tracker.options }

    private func twoTasks() async throws {
        try await screen.bed.task("High", priority: .high)
        try await screen.bed.task("Low", priority: .low)
        await screen.open(.allTasks)
    }

    // MARK: The menus

    @Test func fAddsAFilterAndEscapeClosesTheMenuFirst() async throws {
        try await twoTasks()
        await screen.press(.us(.downArrow), .us("x"), .us("f"))
        let menu = try #require(actions.filterMenu)
        #expect(menu.step == .add)
        // What reaches the window before the menu has the keyboard does nothing to the Tasks.
        #expect(await screen.press(.us("s")))
        #expect(actions.menu == nil)

        await menu.type("high")
        menu.chooseHighlighted()
        await screen.tracker.refresh()
        actions.update()
        #expect(actions.filterMenu == nil)
        #expect(actions.shownGroups.flatMap(\.tasks).count == 1)

        await screen.press(.us("f"))
        #expect(actions.filterMenu?.place == .bar(.add))
        await screen.press(.us(.escape))
        #expect(actions.filterMenu == nil)
        #expect(screen.selected == ["High"])
    }

    @Test func aFilterMenuWithoutAValueLeavesNothingWhenItCloses() async throws {
        try await twoTasks()
        await screen.press(.us("f"))
        let menu = try #require(actions.filterMenu)
        await menu.type("priority")
        menu.chooseHighlighted()
        #expect(options.conditions.count == 1)
        actions.closeFilterMenu()
        #expect(!options.hasFilter)
    }

    @Test func filteringSaysWhyItDoesNotApplyToTheSearch() async throws {
        try await twoTasks()
        screen.tracker.search.text = "High"
        await screen.tracker.search.search()
        await screen.press(.us("f"))
        #expect(actions.filterMenu == nil)
        #expect(actions.notice != nil)
    }

    @Test func shiftVShowsTheDisplayOptionsAndAnotherViewHidesThem() async throws {
        try await twoTasks()
        await screen.press(.us("v", [.shift]))
        #expect(actions.isShowingDisplayOptions)
        await screen.press(.us(.escape))
        #expect(!actions.isShowingDisplayOptions)
        await screen.press(.us("v", [.shift]))
        await screen.open(.today)
        #expect(!actions.isShowingDisplayOptions)
    }

    @Test func theKeysOfTheViewDoNothingOnAnOpenTask() async throws {
        try await twoTasks()
        await screen.press(.us(.downArrow), .us(.return), .us("f"), .us("v", [.shift]))
        #expect(actions.filterMenu == nil)
        #expect(!actions.isShowingDisplayOptions)
    }

    // MARK: Divided groups

    /// Columns by Status, swimlanes by priority.
    private func dividedBoard() async throws {
        try await screen.bed.task("A high", priority: .high)
        try await screen.bed.task("A low 1", priority: .low)
        try await screen.bed.task("A low 2", priority: .low)
        try await screen.bed.task("B low", priority: .low, category: .started)
        await screen.open(.withoutProject, as: .board)
        options.select(subgrouping: try #require(options.subgroupings.first { $0.name == "Priority" }))
        await screen.tracker.refresh()
        actions.update()
    }

    @Test func theKeysGoThroughSwimlanes() async throws {
        try await dividedBoard()
        await screen.press(.us(.downArrow))
        #expect(screen.highlighted == "A high")
        await screen.press(.us(.downArrow))
        #expect(screen.highlighted == "A low 1")
        await screen.press(.us(.rightArrow))
        #expect(screen.highlighted == "B low")
        #expect(actions.reveal?.group == screen.tracker.groups.first { $0.name == "In Progress" }?.id)
        // Its column starts in the second swimlane, not at the start of the board.
        if case .row(let row) = actions.reveal?.target { #expect(row == actions.selection.highlight) } else {
            Issue.record("The board goes to its start")
        }
        await screen.press(.us(.leftArrow), .us(.upArrow))
        #expect(screen.highlighted == "A high")
        await screen.press(.us("a", [.command]))
        #expect(screen.selected == ["A high", "A low 1", "A low 2", "B low"])
    }

    @Test func aTaskMovesByOneWithinItsPart() async throws {
        try await dividedBoard()
        await screen.press(.us(.downArrow), .us(.downArrow), .us(.downArrow, [.option]))
        #expect(actions.shownGroups[1].tasks.compactMap { actions.task($0)?.title } == ["A low 2", "A low 1"])
        // The end of its swimlane: it does not jump into the one above.
        await screen.press(.us(.upArrow, [.option]), .us(.upArrow, [.option]))
        #expect(actions.shownGroups.map { $0.tasks.count } == [1, 2, 1])
        #expect(screen.highlighted == "A low 1")
    }

    @Test func inADividedListTheHighlightFollowsATaskIntoAnotherPart() async throws {
        try await dividedBoard()
        screen.tracker.switchLayout()
        await screen.tracker.refresh()
        actions.update()
        await screen.press(.us(.downArrow), .us(.downArrow), .us("p"))
        #expect(screen.highlighted == "A high")
        try await screen.choose("Urgent")
        #expect(screen.highlighted == "A high")
        #expect(actions.selection.highlight?.group.contains("urgent") == true)
    }
}
