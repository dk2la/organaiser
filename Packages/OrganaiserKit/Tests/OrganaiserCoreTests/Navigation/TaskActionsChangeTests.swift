import Foundation
@testable import OrganaiserCore
import Testing

/// Changing the highlighted Task or the selected ones.
@MainActor
struct TaskActionsChangeTests {
    private let screen = TaskActionsTestbed()
    private var actions: TaskActionsModel { screen.actions }

    private func tasks(_ titles: String...) async throws {
        for title in titles { try await screen.bed.task(title) }
        await screen.open(.allTasks)
    }

    private func current() -> [String] {
        actions.menu?.content.entries.filter(\.isCurrent).map(\.name) ?? []
    }

    // MARK: Properties

    @Test func aPropertyKeyChangesTheHighlightedTask() async throws {
        try await tasks("One", "Two")
        await screen.press(.us(.downArrow), .us("p"))
        #expect(actions.menu?.row == (try screen.row("One")))
        #expect(current() == ["No priority"])
        try await screen.choose("Urgent")
        #expect(screen.tracker.groups.flatMap(\.tasks).map(\.priority) == [.urgent, nil])
        #expect(actions.menu == nil)
        #expect(screen.highlighted == "One")
    }

    @Test func aChangeOfTheSelectionIsOneEntryAndOneUndo() async throws {
        try await tasks("One", "Two", "Three")
        try screen.select("One", "Three")
        let before = try await screen.log().count
        await screen.press(.us("d", [.shift]))
        #expect(actions.menu?.content.prompt == "Set Deadline of 2 Tasks…")
        try await screen.choose("Tomorrow")
        let tomorrow = Day.december(15)
        #expect(screen.tracker.groups.flatMap(\.tasks).map(\.deadline) == [tomorrow, nil, tomorrow])
        #expect(try await screen.log().count == before + 1)
        #expect(screen.selected == ["One", "Three"])

        await screen.press(.us("z", [.command]))
        #expect(screen.tracker.groups.flatMap(\.tasks).allSatisfy { $0.deadline == nil })
        #expect(actions.notice?.hasPrefix("Undone: ") == true)
    }

    @Test func differentValuesMarkNoneAndTheSameValueChangesNothing() async throws {
        try await screen.bed.task("Low", priority: .low)
        try await screen.bed.task("High", priority: .high, deadline: .december(20))
        await screen.open(.allTasks)
        try screen.select("Low", "High")
        await screen.press(.us("p"))
        #expect(current().isEmpty)
        try await screen.choose("Low")
        #expect(screen.tracker.groups.flatMap(\.tasks).allSatisfy { $0.priority == .low })
        let before = try await screen.log().count
        await screen.press(.us("p"))
        #expect(current() == ["Low"])
        try await screen.choose("Low")
        #expect(try await screen.log().count == before)
        // The value that only one of them has can be removed.
        await screen.press(.us("d", [.shift]))
        try await screen.choose("Remove Deadline")
        #expect(screen.tracker.groups.flatMap(\.tasks).allSatisfy { $0.deadline == nil })
    }

    @Test func aStatusOfOneProjectIsChosenByName() async throws {
        _ = try await screen.bed.project("Work", "WORK")
        try await screen.bed.task("One", in: "WORK")
        try await screen.bed.task("Two", in: "WORK", category: .started)
        await screen.open(.allTasks)
        await screen.press(.us("a", [.command]), .us("s"))
        #expect(actions.menu?.content.entries.map(\.name).contains("In Progress") == true)
        #expect(current().isEmpty)
        try await screen.choose("In Progress")
        #expect(screen.tracker.outline == ["Started: Two, One"] || screen.tracker.outline == ["Started: One, Two"])
    }

    @Test func acrossProjectsAStatusIsChosenByCategory() async throws {
        _ = try await screen.bed.project("Work", "WORK")
        try await screen.bed.task("One", in: "WORK")
        try await screen.bed.task("Two")
        await screen.open(.allTasks)
        await screen.press(.us("a", [.command]), .us("s"))
        #expect(actions.menu?.content.entries.map(\.name)
            == ["Backlog", "Unstarted", "Started", "Completed", "Canceled"])
        #expect(current() == ["Backlog"])
        let before = try await screen.log().count
        try await screen.choose("Completed")
        #expect(try await screen.log().count == before + 1)
        for task in screen.tracker.groups.flatMap(\.tasks) {
            let status = try #require(screen.tracker.result?.status(of: task))
            #expect(status.category == .completed)
            #expect(status.projectID == task.projectID)
        }
    }

    @Test func tasksMoveToAProjectAndOutOfIt() async throws {
        _ = try await screen.bed.project("Work", "WORK")
        try await screen.bed.task("One", in: "WORK")
        try await screen.bed.task("Two")
        await screen.open(.allTasks)
        await screen.press(.us("a", [.command]), .us("m", [.shift, .command]))
        try await screen.choose("Work")
        #expect(screen.tracker.groups.flatMap(\.tasks).map(\.key.description) == ["WORK-1", "WORK-2"])
        await screen.press(.us("m", [.shift, .command]))
        try await screen.choose("No Project")
        #expect(screen.tracker.groups.flatMap(\.tasks).allSatisfy { $0.projectID == nil })
    }

    @Test func aRowsOwnMenuIsForThatRowUnlessItIsSelected() async throws {
        try await tasks("One", "Two", "Three")
        try screen.select("One", "Two")
        actions.perform(.setPriority, on: try screen.row("Three"))
        await actions.settle()
        try await screen.choose("Low")
        actions.perform(.setPriority, on: try screen.row("Two"))
        await actions.settle()
        try await screen.choose("High")
        #expect(screen.tracker.groups.flatMap(\.tasks).map(\.priority) == [.high, .high, .low])
    }

    @Test func aMenuClosesWhenItsTaskLeavesTheView() async throws {
        try await tasks("One", "Two")
        await screen.press(.us(.downArrow), .us("p"))
        _ = try await screen.bed.commands.execute(DeleteTask(task: "T-1"), as: .agent(name: "Claude"))
        await screen.tracker.refresh()
        actions.update()
        #expect(actions.menu == nil)
        #expect(screen.highlighted == "Two")
    }

    // MARK: Trash

    @Test func theSelectionGoesToTrashAsOneChange() async throws {
        try await tasks("One", "Two", "Three")
        try screen.select("One", "Two")
        let before = try await screen.log().count
        await screen.press(.us(.delete, [.command]))
        #expect(screen.tracker.outline == ["Backlog: Three"])
        #expect(try await screen.log().count == before + 1)
        #expect(screen.highlighted == "Three")
        #expect(actions.notice == "2 Tasks moved to Trash")
        #expect(actions.toasts.toast?.canUndo == true)
        await screen.press(.us("z", [.command]))
        #expect(screen.tracker.outline == ["Backlog: One, Two, Three"])
        #expect(actions.notice == nil)
    }

    @Test func afterANewerChangeUndoIsAboutThatOne() async throws {
        try await tasks("One", "Two")
        await screen.press(.us(.downArrow), .us(.delete, [.command]))
        #expect(actions.notice == "Task moved to Trash")
        await screen.press(.us(.downArrow), .us("d", [.shift]))
        try await screen.choose("Tomorrow")
        #expect(actions.notice == nil)
        await screen.press(.us("z", [.command]))
        #expect(screen.tracker.outline == ["Backlog: Two"])
        #expect(screen.tracker.groups.flatMap(\.tasks).allSatisfy { $0.deadline == nil })
    }

    @Test func anAgentsChangeIsNotUndone() async throws {
        try await tasks("One")
        _ = try await screen.bed.commands.execute(EditTask(task: "T-1", title: "By Claude"), as: .agent(name: "Claude"))
        await screen.press(.us("z", [.command]))
        #expect(actions.notice != nil)
        #expect(screen.tracker.groups.flatMap(\.tasks).map(\.title) != ["One"])
    }

    // MARK: The Manual order

    @Test func aTaskMovesByOneAlsoWhenPressedQuickly() async throws {
        try await tasks("One", "Two", "Three", "Four")
        await screen.press(.us(.downArrow), .us(.downArrow, [.option]), .us(.downArrow, [.option]))
        #expect(screen.tracker.outline == ["Backlog: Two, Three, One, Four"])
        #expect(screen.highlighted == "One")
        await screen.press(.us(.upArrow, [.option]))
        #expect(screen.tracker.outline == ["Backlog: Two, One, Three, Four"])
    }

    @Test func theSelectionMovesTogetherAsOneChange() async throws {
        try await tasks("One", "Two", "Three", "Four")
        try screen.select("Two", "Four")
        let before = try await screen.log().count
        await screen.press(.us(.upArrow, [.option]))
        #expect(screen.tracker.outline == ["Backlog: Two, Four, One, Three"])
        #expect(try await screen.log().count == before + 1)
        await screen.press(.us(.upArrow, [.option]))  // At the top already.
        #expect(try await screen.log().count == before + 1)
        await screen.press(.us(.downArrow, [.option, .shift]))
        #expect(screen.tracker.outline == ["Backlog: One, Three, Two, Four"])
        await screen.press(.us(.upArrow, [.option, .shift]))
        #expect(screen.tracker.outline == ["Backlog: Two, Four, One, Three"])
    }

    @Test func inAnotherOrderATaskStaysAndTheReasonIsShown() async throws {
        try await screen.bed.task("One", planned: .december(14))
        try await screen.bed.task("Two", planned: .december(14))
        await screen.open(.today)
        let before = try await screen.log().count
        await screen.press(.us(.downArrow), .us(.downArrow, [.option]))
        #expect(actions.notice
            == "Tasks move by hand only in the Manual order. This view is ordered by Priority.")
        #expect(try await screen.log().count == before)
    }

    @Test func closedTasksAndTasksOfDifferentGroupsSayWhyTheyStay() async throws {
        try await screen.bed.task("Idea")
        try await screen.bed.task("Other idea")
        try await screen.bed.task("Doing", category: .started)
        try await screen.bed.task("Done", category: .completed)
        await screen.open(.withoutProject)
        actions.point(at: try screen.row("Done"))
        await screen.press(.us(.upArrow, [.option]))
        #expect(actions.notice == "Closed Tasks are ordered by when they were closed.")
        try screen.select("Doing", "Other idea")
        await screen.press(.us(.upArrow, [.option]))
        #expect(actions.notice?.hasPrefix("Tasks of different groups") == true)
        // To the top each moves within its own group.
        await screen.press(.us(.upArrow, [.option, .shift]))
        #expect(screen.tracker.outline == ["In Progress: Doing", "Backlog: Other idea, Idea", "Done: Done"])
    }

    // MARK: The open Task

    @Test func theKeysWorkOnTheOpenTask() async throws {
        try await tasks("One", "Two")
        await screen.press(.us(.downArrow), .us(.return))
        #expect(await screen.press(.us("p")))  // The page is still loading.
        let page = TaskPageModel(commands: screen.bed.commands, taskID: try screen.row("One").task)
        await page.refresh()
        actions.page = page
        await screen.press(.us("p"))
        #expect(page.openMenu == .property(.priority))
        #expect(actions.menu == nil)
        await screen.press(.us(.escape))
        #expect(page.openMenu == nil)
        #expect(screen.navigator.openTask == page.taskID)
        await screen.press(.us(.delete, [.command]))
        #expect(screen.navigator.openTask == nil)
        #expect(screen.tracker.outline == ["Backlog: Two"])
    }

    @Test func whilePeekingTheMenuOpensInThePeekUnlessTasksAreSelected() async throws {
        try await tasks("One", "Two")
        await screen.press(.us(.downArrow), .us(.space))
        let page = TaskPageModel(commands: screen.bed.commands, taskID: try screen.row("One").task)
        await page.refresh()
        actions.page = page
        await screen.press(.us("s"))
        #expect(page.openMenu == .property(.status))
        page.openMenu = nil
        await screen.press(.us("a", [.command]), .us("s"))
        #expect(page.openMenu == nil)
        #expect(actions.menu != nil)
    }
}
