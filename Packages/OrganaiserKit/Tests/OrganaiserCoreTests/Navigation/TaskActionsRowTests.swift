import Foundation
@testable import OrganaiserCore
import Testing

/// What a row or card offers by itself, on the Mac and the iPhone: its menu, completing and dragging.
@MainActor
struct TaskActionsRowTests {
    private let screen = TaskActionsTestbed()

    // MARK: The menu

    @Test func aTaskOffersItsActionsInOneList() async throws {
        for title in ["First", "Second", "Third"] { try await screen.bed.task(title) }
        await screen.open(.allTasks)
        #expect(try menu("Second") == [
            [.openTask],
            [.changeStatus, .setPriority, .setLabels, .setAgent, .moveToProject, .setPlannedDate, .setDeadline],
            [.setParent, .setBlockedBy, .setBlocks, .setRelated, .setDuplicateOf, .addSubtask],
            [.moveUp, .moveDown, .moveToTop, .moveToBottom],
            [.copyBranchName], [.moveToTrash]
        ])
        // The ends of the group offer only the ways that lead somewhere.
        #expect(try menu("First")[3] == [.moveDown, .moveToBottom])
        #expect(try menu("Third")[3] == [.moveUp, .moveToTop])
    }

    @Test func everyActionOfTheMenuCanBeCarriedOutOnItsRow() async throws {
        for title in ["First", "Second", "Third"] { try await screen.bed.task(title) }
        await screen.open(.allTasks)
        for action in try menu("Second").joined() {
            #expect(screen.actions.perform(action, on: try screen.row("Second")), "\(action.title)")
            screen.navigator.closeScreens(over: .tracker)
            screen.actions.closeMenu()
            await screen.actions.settle()
            screen.actions.closeMenu()
            if action == .moveToTrash { break }
        }
        #expect(screen.tracker.outline == ["Backlog: First, Third"])
    }

    @Test func onlyOpenTasksInTheManualOrderCanBeReordered() async throws {
        for title in ["First", "Second"] {
            try await screen.bed.task(title, planned: .december(14))
            try await screen.bed.task("\(title) closed", category: .completed)
        }
        await screen.open(.today)
        #expect(!screen.actions.canReorder)
        #expect(!(try menu("First").joined().contains(.moveDown)))
        await screen.open(.allTasks)
        #expect(screen.actions.canReorder)
        #expect(try menu("First").joined().contains(.moveDown))
        #expect(try menu("First closed").contains { $0.contains(.moveUp) } == false)
        let options = screen.tracker.options
        options.select(ordering: try #require(options.orderings.first { $0.name == "Priority" }))
        #expect(!screen.actions.canReorder)
    }

    // MARK: Completing

    @Test func completingATaskAndOpeningItAgain() async throws {
        _ = try await screen.bed.project("Work", "WORK")
        try await screen.bed.task("Write report", in: "WORK", category: .started)
        await screen.open(.allTasks)
        screen.actions.toggleCompleted(on: try screen.row("Write report"))
        await screen.actions.settle()
        #expect(screen.tracker.outline == ["Completed: Write report"])
        screen.actions.toggleCompleted(on: try screen.row("Write report"))
        await screen.actions.settle()
        #expect(screen.tracker.outline == ["Unstarted: Write report"])
    }

    // MARK: Dragging

    @Test func aDraggedTaskIsAtItsNewPlaceAtOnceAndStaysThere() async throws {
        for title in ["First", "Second", "Third"] { try await screen.bed.task(title) }
        await screen.open(.allTasks)
        screen.actions.moveRows([0], to: 3, in: GroupPart(try group("Backlog")))
        #expect(screen.tracker.outline == ["Backlog: Second, Third, First"])
        await screen.actions.settle()
        #expect(screen.tracker.outline == ["Backlog: Second, Third, First"])
        screen.actions.moveRows([2], to: 0, in: GroupPart(try group("Backlog")))
        // The next drag does not wait for the one before.
        screen.actions.moveRows([1], to: 3, in: GroupPart(try group("Backlog")))
        await screen.actions.settle()
        #expect(screen.tracker.outline == ["Backlog: First, Third, Second"])
        await screen.tracker.refresh()
        #expect(screen.tracker.outline == ["Backlog: First, Third, Second"])
    }

    @Test func aTaskIsDraggedWithinAPartOfItsGroup() async throws {
        for title in ["First", "Second", "Third"] { try await screen.bed.task(title) }
        await screen.open(.allTasks)
        let options = screen.tracker.options
        options.select(subgrouping: try #require(options.subgroupings.first { $0.name == "Priority" }))
        await screen.tracker.refresh()
        func part() throws -> GroupPart { try #require(try group("Backlog").parts.first) }
        #expect(try part().subgroup != nil)

        screen.actions.moveRows([0], to: 3, in: try part())
        #expect(try part().tasks.map(\.title) == ["Second", "Third", "First"])
        await screen.actions.settle()
        await screen.tracker.refresh()
        #expect(try part().tasks.map(\.title) == ["Second", "Third", "First"])
    }

    @Test func aTaskDroppedWhereItWasChangesNothing() async throws {
        for title in ["First", "Second"] { try await screen.bed.task(title) }
        await screen.open(.allTasks)
        let before = try await screen.log().count
        screen.actions.moveRows([0], to: 1, in: GroupPart(try group("Backlog")))
        await screen.actions.settle()
        #expect(try await screen.log().count == before)
    }

    @Test func closedTasksStayAfterTheOpenOnes() async throws {
        for title in ["First", "Second"] { try await screen.bed.task(title) }
        try await screen.bed.task("Closed", category: .completed)
        await screen.open(.allTasks)
        let options = screen.tracker.options
        options.select(grouping: try #require(options.groupings.first { $0.name == "Priority" }))
        await screen.tracker.refresh()
        let all = try #require(screen.tracker.groups.first { $0.tasks.count == 3 })
        #expect(all.tasks.map(\.title) == ["First", "Second", "Closed"])
        screen.actions.moveRows([0], to: 3, in: GroupPart(all))
        await screen.actions.settle()
        #expect(screen.tracker.groups.first { $0.id == all.id }?.tasks.map(\.title) == ["Second", "First", "Closed"])
        let before = try await screen.log().count
        let now = try #require(screen.tracker.groups.first { $0.id == all.id })
        screen.actions.moveRows([2], to: 0, in: GroupPart(now))
        await screen.actions.settle()
        #expect(try await screen.log().count == before)
    }

    // MARK: The column of a board that shows one at a time

    @Test func aBoardStartsWithWhatIsUnderWayAndKeepsTheChosenColumn() async throws {
        try await screen.bed.task("Later")
        try await screen.bed.task("Now", category: .started)
        await screen.open(.withoutProject, as: .board)
        #expect(shownColumn == "In Progress")

        // The column stays when its last Task leaves it.
        screen.actions.toggleCompleted(on: try screen.row("Now"))
        await screen.actions.settle()
        #expect(shownColumn == "In Progress")
        screen.tracker.showColumn(try group("Backlog").id)
        await screen.tracker.refresh()
        #expect(shownColumn == "Backlog")

        await screen.open(.today)
        await screen.open(.withoutProject, as: .board)
        #expect(shownColumn == "Backlog")
        // Other columns: the chosen one is gone.
        let options = screen.tracker.options
        options.select(grouping: try #require(options.groupings.first { $0.name == "Priority" }))
        await screen.tracker.refresh()
        #expect(shownColumn == screen.tracker.groups.first { !$0.tasks.isEmpty }?.name)
    }

    @Test func aNewTaskGoesIntoTheShownColumnWhereItCan() async throws {
        try await screen.bed.task("Now", category: .started)
        await screen.open(.withoutProject, as: .board)
        #expect(screen.tracker.shownColumnForNewTask?.name == "In Progress")
        screen.tracker.showColumn(try group("Done").id)
        #expect(screen.tracker.shownColumnForNewTask == nil)
        await screen.open(.allTasks)
        #expect(screen.tracker.shownColumnForNewTask == nil)
    }

    @Test func aBoardWithoutTasksStartsAtItsFirstColumn() async {
        await screen.open(.withoutProject, as: .board)
        #expect(shownColumn == "Backlog")
    }

    private var shownColumn: String? {
        screen.tracker.groups.first { $0.id == screen.tracker.shownColumn }?.name
    }

    private func menu(_ title: String) throws -> [[AppAction]] {
        screen.actions.touchActions(on: try screen.row(title))
    }

    private func group(_ name: String) throws -> TaskGroup {
        try #require(screen.tracker.groups.first { $0.name == name })
    }
}
