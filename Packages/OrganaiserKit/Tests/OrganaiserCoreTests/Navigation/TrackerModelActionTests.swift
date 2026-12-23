import Foundation
import OrganaiserCore
import Testing

/// What can be done with a Task from its row or card, on the Mac and the iPhone.
@MainActor
struct TrackerModelActionTests {
    private let bed = ViewTestbed()
    private let tracker: TrackerModel

    init() {
        tracker = TrackerModel(commands: bed.commands)
    }

    // MARK: The list of actions

    @Test func aTaskOffersItsActionsInOneList() async throws {
        for title in ["First", "Second", "Third"] { try await bed.task(title) }
        try await show(.allTasks)
        let group = try group("Backlog")
        #expect(tracker.actions(for: group.tasks[1], in: group) == [
            [.open],
            [.set(.status), .set(.priority), .set(.project), .set(.plannedDate), .set(.deadline)],
            [.reorder(.up), .reorder(.down), .reorder(.top), .reorder(.bottom)],
            [.copyKey],
            [.moveToTrash]
        ])
        // The ends of the group offer only the ways that lead somewhere.
        #expect(tracker.actions(for: group.tasks[0], in: group)[2] == [.reorder(.down), .reorder(.bottom)])
        #expect(tracker.actions(for: group.tasks[2], in: group)[2] == [.reorder(.up), .reorder(.top)])
    }

    @Test func onlyTheManualOrderCanBeChanged() async throws {
        for title in ["First", "Second"] { try await bed.task(title, planned: .december(14)) }
        try await show(.today)
        let planned = try group("Planned for today")
        #expect(!tracker.canReorder)
        #expect(!tracker.actions(for: planned.tasks[0], in: planned).joined().contains(.reorder(.down)))
        try await show(.allTasks)
        #expect(tracker.canReorder)
        tracker.options.select(ordering: try #require(tracker.options.orderings.first { $0.name == "Priority" }))
        #expect(!tracker.canReorder)
    }

    // MARK: Completing

    @Test func completingATaskAndOpeningItAgain() async throws {
        _ = try await bed.project("Work", "WORK")
        try await bed.task("Write report", in: "WORK", category: .started)
        try await show(.allTasks)
        await tracker.toggleCompleted(try task("Write report"))
        #expect(tracker.outline == ["Completed: Write report"])
        #expect(tracker.result?.status(of: try task("Write report"))?.name == "Done")
        await tracker.toggleCompleted(try task("Write report"))
        #expect(tracker.outline == ["Unstarted: Write report"])
    }

    // MARK: Setting a property

    @Test func thePropertyMenuOfATaskShowsItsValue() async throws {
        _ = try await bed.project("Work", "WORK")
        try await bed.task("Write report", in: "WORK", priority: .high, deadline: .december(18))
        try await show(.allTasks)
        let task = try task("Write report")
        #expect(tracker.propertyMenu(.status, of: task).entries.first(where: \.isCurrent)?.name == "Backlog")
        #expect(tracker.propertyMenu(.priority, of: task).entries.first(where: \.isCurrent)?.name == "High")
        #expect(tracker.propertyMenu(.project, of: task).entries.first(where: \.isCurrent)?.name == "Work")
        #expect(tracker.propertyMenu(.deadline, of: task).currentDay == .december(18))
        #expect(tracker.propertyMenu(.plannedDate, of: task).currentDay == nil)
    }

    @Test func choosingInAPropertyMenuChangesTheTask() async throws {
        let work = try await bed.project("Work", "WORK")
        try await bed.task("Write report")
        try await show(.allTasks)
        await tracker.set(.deadline, to: .day(.december(18)), on: [try task("Write report").id])
        await tracker.set(.plannedDate, to: .day(.december(15)), on: [try task("Write report").id])
        await tracker.set(.priority, to: .priority(.high), on: [try task("Write report").id])
        await tracker.set(.project, to: .project(work), on: [try task("Write report").id])
        var changed = try task("Write report")
        #expect(changed.deadline == .december(18))
        #expect(changed.plannedDate == .december(15))
        #expect(changed.priority == .high)
        #expect(changed.key.description == "WORK-1")
        let status = try #require(tracker.result?.statuses(for: changed).first { $0.name == "In Progress" })
        await tracker.set(.status, to: .status(status), on: [changed.id])
        #expect(tracker.outline == ["Started: Write report"])

        await tracker.set(.deadline, to: .day(nil), on: [changed.id])
        await tracker.set(.plannedDate, to: .day(nil), on: [changed.id])
        await tracker.set(.priority, to: .priority(nil), on: [changed.id])
        await tracker.set(.project, to: .project(nil), on: [changed.id])
        changed = try task("Write report")
        #expect(changed.deadline == nil && changed.plannedDate == nil && changed.priority == nil)
        #expect(changed.projectID == nil)
    }

    // MARK: Reordering

    @Test func aDraggedTaskIsAtItsNewPlaceAtOnceAndStaysThere() async throws {
        for title in ["First", "Second", "Third"] { try await bed.task(title) }
        try await show(.allTasks)
        let toTheEnd = tracker.moveRows(IndexSet(integer: 0), to: 3, in: try group("Backlog"))
        #expect(tracker.outline == ["Backlog: Second, Third, First"])
        await toTheEnd.value
        #expect(tracker.outline == ["Backlog: Second, Third, First"])
        await tracker.moveRows(IndexSet(integer: 2), to: 0, in: try group("Backlog")).value
        await tracker.moveRows(IndexSet(integer: 1), to: 3, in: try group("Backlog")).value
        #expect(tracker.outline == ["Backlog: First, Third, Second"])
        await tracker.refresh()
        #expect(tracker.outline == ["Backlog: First, Third, Second"])
    }

    @Test func aTaskDroppedWhereItWasChangesNothing() async throws {
        for title in ["First", "Second"] { try await bed.task(title) }
        try await show(.allTasks)
        let before = try await bed.commands.execute(ListActivityLog(), as: .user).count
        await tracker.moveRows(IndexSet(integer: 0), to: 1, in: try group("Backlog")).value
        #expect(try await bed.commands.execute(ListActivityLog(), as: .user).count == before)
    }

    @Test func aTaskMovesByStepsWithinItsGroup() async throws {
        for title in ["First", "Second", "Third"] { try await bed.task(title) }
        try await bed.task("Other", category: .started)
        try await show(.withoutProject)
        await tracker.reorder(try task("Third"), .up, in: try group("Backlog"))
        #expect(try group("Backlog").tasks.map(\.title) == ["First", "Third", "Second"])
        await tracker.reorder(try task("First"), .down, in: try group("Backlog"))
        #expect(try group("Backlog").tasks.map(\.title) == ["Third", "First", "Second"])
        await tracker.reorder(try task("Second"), .top, in: try group("Backlog"))
        #expect(try group("Backlog").tasks.map(\.title) == ["Second", "Third", "First"])
        await tracker.reorder(try task("Second"), .bottom, in: try group("Backlog"))
        #expect(try group("Backlog").tasks.map(\.title) == ["Third", "First", "Second"])
        #expect(try group("In Progress").tasks.map(\.title) == ["Other"])
    }

    // MARK: The column of a board that shows one at a time

    @Test func aBoardStartsWithWhatIsUnderWayAndKeepsTheChosenColumn() async throws {
        try await bed.task("Later")
        try await bed.task("Now", category: .started)
        tracker.open(.withoutProject)
        tracker.switchLayout()
        await tracker.refresh()
        #expect(shownColumn == "In Progress")

        // The column stays when its last Task leaves it.
        await tracker.toggleCompleted(try task("Now"))
        #expect(shownColumn == "In Progress")
        tracker.showColumn(try group("Backlog").id)
        await tracker.refresh()
        #expect(shownColumn == "Backlog")

        try await show(.today)
        try await show(.withoutProject)
        #expect(shownColumn == "Backlog")
        // Other columns: the chosen one is gone.
        tracker.options.select(grouping: try #require(tracker.options.groupings.first { $0.name == "Priority" }))
        await tracker.refresh()
        #expect(shownColumn == tracker.groups.first { !$0.tasks.isEmpty }?.name)
    }

    @Test func aBoardWithoutTasksStartsAtItsFirstColumn() async {
        tracker.open(.withoutProject)
        tracker.switchLayout()
        await tracker.refresh()
        #expect(shownColumn == "Backlog")
    }

    private var shownColumn: String? {
        tracker.groups.first { $0.id == tracker.shownColumn }?.name
    }

    private func show(_ view: TrackerViewID) async throws {
        tracker.open(view)
        await tracker.refresh()
    }

    private func group(_ name: String) throws -> TaskGroup {
        try #require(tracker.groups.first { $0.name == name })
    }

    private func task(_ title: String) throws -> OrganaiserCore.Task {
        try #require(tracker.groups.flatMap(\.tasks).first { $0.title == title })
    }
}
