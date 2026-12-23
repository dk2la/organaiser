import Foundation
import OrganaiserCore
import Testing

/// The order of Tasks within a group.
struct ViewOrderingTests {
    private func titles(_ bed: ViewTestbed, by ordering: TaskOrdering?) async throws -> [String] {
        try await bed.view(ViewQuery(ordering: ordering)).groups.flatMap(\.tasks).map(\.title)
    }

    @Test func theUsersOwnOrderIsTheDefaultAndStartsOldestFirst() async throws {
        let bed = ViewTestbed()
        try await bed.task("First")
        try await bed.task("Second")

        #expect(try await titles(bed, by: nil) == ["First", "Second"])
        #expect(try await titles(bed, by: .manual) == ["First", "Second"])
    }

    @Test func urgentComesFirstAndNoPriorityLast() async throws {
        let bed = ViewTestbed()
        try await bed.task("None")
        try await bed.task("Low", priority: .low)
        try await bed.task("High", priority: .high)
        try await bed.task("Urgent", priority: .urgent)
        try await bed.task("Medium", priority: .medium)
        try await bed.task("High too", priority: .high)

        #expect(try await titles(bed, by: .priority) == ["Urgent", "High", "High too", "Medium", "Low", "None"])
    }

    @Test func theEarliestDayComesFirstAndNoDayLast() async throws {
        let bed = ViewTestbed()
        try await bed.task("None")
        try await bed.task("January", deadline: Day(year: 2027, month: 1, day: 2), planned: .december(16))
        try await bed.task("December", deadline: .december(20), planned: .december(17))

        #expect(try await titles(bed, by: .deadline) == ["December", "January", "None"])
        #expect(try await titles(bed, by: .plannedDate) == ["January", "December", "None"])
    }

    @Test func theNewestAndTheLatestChangedComeFirst() async throws {
        let bed = ViewTestbed()
        try await bed.task("First")
        try await bed.task("Second")
        try await bed.task("Third")
        bed.clock.advance(by: 60)
        try await bed.commands.execute(SetTaskPriority(task: "T-2", priority: .low), as: .user)

        #expect(try await titles(bed, by: .created) == ["Third", "Second", "First"])
        #expect(try await titles(bed, by: .updated) == ["Second", "Third", "First"])
    }

    @Test func statusOrderIsTheBoardOrderAlsoAcrossProjects() async throws {
        let bed = ViewTestbed()
        _ = try await bed.project("Organaiser", "ORG")
        let review = try await bed.commands.execute(
            CreateStatus(name: "Review", category: .started, projectKey: "ORG"), as: .user)
        let sketch = try await bed.task("Review", in: "ORG")
        _ = try await bed.commands.execute(MoveTask(task: sketch, statusID: review.id), as: .user)
        try await bed.task("Done", category: .completed)
        try await bed.task("In Progress", in: "ORG", category: .started)
        try await bed.task("Backlog")

        #expect(try await titles(bed, by: .status) == ["Backlog", "In Progress", "Review", "Done"])
    }
}

/// How long completed and canceled Tasks stay in a view.
struct ViewClosedTasksTests {
    private static let day: TimeInterval = 24 * 60 * 60

    /// Tasks closed 0, 3, 20 and 40 days ago, and an open one.
    private func tracker() async throws -> ViewTestbed {
        let bed = ViewTestbed()
        try await bed.task("40 days", category: .completed)
        bed.clock.advance(by: 20 * Self.day)
        try await bed.task("20 days", category: .canceled)
        bed.clock.advance(by: 17 * Self.day)
        try await bed.task("3 days", category: .completed)
        bed.clock.advance(by: 3 * Self.day)
        try await bed.task("Now", category: .canceled)
        try await bed.task("Open")
        return bed
    }

    @Test(arguments: [
        (ClosedTasks?.none, ["Open", "Now", "3 days"], 2),
        (.day, ["Open", "Now"], 3),
        (.week, ["Open", "Now", "3 days"], 2),
        (.month, ["Open", "Now", "3 days", "20 days"], 1),
        (.all, ["Open", "Now", "3 days", "20 days", "40 days"], 0),
        (.hidden, ["Open"], 4)
    ])
    func closedTasksShowForTheChosenTime(closed: ClosedTasks?, titles: [String], hidden: Int) async throws {
        let view = try await tracker().view(ViewQuery(closed: closed))

        // In the user's own order the open Tasks come first, then the latest closed.
        #expect(view.groups.flatMap(\.tasks).map(\.title) == titles)
        #expect(view.count == titles.count)
        #expect(view.hiddenClosedCount == hidden)
    }

    @Test func eachGroupCountsTheClosedTasksItLeavesOut() async throws {
        let view = try await tracker().view(ViewQuery(grouping: .status, showsEmptyGroups: true))

        #expect(view.outline == ["Backlog: Open", "To Do: ", "In Progress: ", "Done: 3 days", "Canceled: Now"])
        #expect(view.groups.map(\.hiddenClosedCount) == [0, 0, 0, 1, 1])
    }
}
