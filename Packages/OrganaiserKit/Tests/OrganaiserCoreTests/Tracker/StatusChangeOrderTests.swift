import Foundation
import OrganaiserCore
import Testing

/// Where a Task goes in the Manual order when its Status changes.
struct StatusChangeOrderTests {
    /// Three Tasks in Backlog and two in progress, created one after the other in this order.
    private func tracker() async throws -> ViewTestbed {
        let bed = ViewTestbed()
        try await bed.task("B1")
        try await bed.task("P1", category: .started)
        try await bed.task("B2")
        try await bed.task("P2", category: .started)
        try await bed.task("B3")
        // Moving P2 put it above P1.
        #expect(try await bed.board() == ["Backlog: B1, B2, B3", "In Progress: P2, P1"])
        return bed
    }

    @Test func aCommandPutsTheTaskAtTheTopOfItsNewGroup() async throws {
        let bed = try await tracker()

        _ = try await bed.commands.execute(MoveTask(task: "T-5", statusID: try await bed.status(.started)), as: .user)

        #expect(try await bed.board() == ["Backlog: B1, B2", "In Progress: B3, P2, P1"])
        // Right above the group, not above everything else.
        #expect(try await bed.order() == ["B1", "B3", "P2", "P1", "B2"])
    }

    @Test func theGroupCanHaveTasksOfSeveralProjects() async throws {
        let bed = try await tracker()
        _ = try await bed.project("Work", "WORK")
        try await bed.task("W1", in: "WORK")
        try await bed.task("W2", in: "WORK", category: .started)
        try await bed.task("W3", in: "WORK")

        _ = try await bed.commands.execute(MoveTask(task: "WORK-1", category: .started), as: .user)

        let categories = try await bed.view(ViewQuery(grouping: .statusCategory))
        #expect(categories.outline == ["Backlog: B1, B2, B3, W3", "Started: W1, W2, P2, P1"])
        #expect(try await bed.view(.board(.project("WORK"))).groups[2].tasks.map(\.title) == ["W1", "W2"])
    }

    @Test func severalTasksGoToTheTopInTheOrderTheyHave() async throws {
        let bed = try await tracker()

        _ = try await bed.commands.execute(UpdateTasks([
            TaskUpdate(task: "T-5", fields: TaskFields(category: .started)),
            TaskUpdate(task: "T-1", fields: TaskFields(status: "In Progress")),
            TaskUpdate(task: "T-3", fields: TaskFields(priority: .high))
        ]), as: .user)

        #expect(try await bed.board() == ["Backlog: B2", "In Progress: B1, B3, P2, P1"])
    }

    @Test func withoutANewStatusOrInAnEmptyGroupTheTaskStaysWhereItIs() async throws {
        let bed = try await tracker()
        let order = try await bed.order()

        _ = try await bed.commands.execute(MoveTask(task: "T-2", category: .started), as: .user)
        _ = try await bed.commands.execute(MoveTask(task: "T-3", category: .unstarted), as: .user)

        #expect(try await bed.order() == order)
    }

    @Test func closingKeepsThePlaceAndReopeningPutsTheTaskAtTheTop() async throws {
        let bed = try await tracker()
        _ = try await bed.commands.execute(MoveTask(task: "T-1", category: .completed), as: .user)
        bed.clock.advance(by: 1)
        _ = try await bed.commands.execute(MoveTask(task: "T-3", category: .completed), as: .user)
        // The latest closed comes first, whatever the Manual order.
        #expect(try await bed.order() == ["P2", "P1", "B3", "B2", "B1"])

        try await bed.commands.execute(UndoChange(entryID: try await bed.commands.lastEntry().id), as: .user)
        #expect(try await bed.order() == ["P2", "P1", "B2", "B3", "B1"])

        _ = try await bed.commands.execute(MoveTask(task: "T-1", category: .started), as: .user)
        #expect(try await bed.board() == ["Backlog: B2, B3", "In Progress: B1, P2, P1"])
    }

    // MARK: Dropping into a group

    @Test func aDropIntoAnotherColumnUsesThePlaceItIsDroppedAt() async throws {
        let bed = try await tracker()
        let before = try await bed.board()

        try await bed.reorder(ReorderTasks(
            ["T-3", "T-1"], after: "T-4", before: "T-2",
            set: TaskFields(status: try await bed.status(.started).uuidString)))

        #expect(try await bed.board() == ["Backlog: B3", "In Progress: P2, B1, B2, P1"])
        let entry = try await bed.commands.lastEntry()
        #expect(entry.commandName == "reorder_tasks")
        #expect(entry.changes.count == 2)
        #expect(entry.summary.hasPrefix("Moved Task T-"))
        try await bed.commands.execute(UndoChange(entryID: entry.id), as: .user)
        #expect(try await bed.board() == before)
    }

    @Test func aDropCanChangeAnyFieldAndAlsoClearOne() async throws {
        let bed = ViewTestbed()
        _ = try await bed.project("Work", "WORK")
        try await bed.task("A", priority: .high)
        try await bed.task("B", priority: .low)
        try await bed.task("C")

        try await bed.reorder(ReorderTasks(["T-3"], after: "T-1", set: TaskFields(priority: .high)))
        try await bed.reorder(ReorderTasks(["T-2"], to: .top, clear: [.priority]))
        #expect(try await bed.view(ViewQuery(grouping: .priority)).outline == ["High: A, C", "No priority: B"])

        try await bed.reorder(ReorderTasks(["T-1"], to: .bottom, set: TaskFields(projectKey: "WORK")))
        #expect(try await bed.view(ViewQuery(grouping: .project)).outline == ["Work: A", "No Project: B, C"])
    }

    @Test func aDropThatIsNotPossibleChangesNothing() async throws {
        let bed = try await tracker()
        let order = try await bed.order()

        await #expect {
            try await bed.reorder(ReorderTasks(["T-1", "T-3"], to: .top, set: TaskFields(status: "Review")))
        } throws: { error in
            guard case .item(path: "tasks[0]", name: "T-1", _) = error as? CommandError else { return false }
            return true
        }

        #expect(try await bed.order() == order)
    }
}

private extension ViewTestbed {
    /// The columns with Tasks of the board of Tasks without a Project.
    func board() async throws -> [String] {
        try await view(ViewQuery(filter: .project(nil), grouping: .status)).outline
    }

    /// The Status of `category` for Tasks without a Project.
    func status(_ category: StatusCategory) async throws -> Status.ID {
        try #require(try await commands.statuses().first { $0.category == category }).id
    }
}
