import Foundation
import OrganaiserCore
import Testing

/// Tasks are named by a number, groups by a letter.
@MainActor
struct TaskSelectionModelTests {
    private let ids = (0..<10).map { _ in UUID() }

    private func group(_ id: String, _ tasks: [Int]) -> TaskGroupRows {
        TaskGroupRows(id: id, tasks: tasks.map { ids[$0] })
    }

    private func model(_ layout: ViewLayout, _ groups: [TaskGroupRows]) -> TaskSelectionModel {
        let model = TaskSelectionModel()
        model.show(groups, as: layout)
        return model
    }

    /// The highlighted row as "a1": the group and the Task.
    private func highlight(_ model: TaskSelectionModel) -> String? {
        model.highlight.flatMap { row in ids.firstIndex(of: row.task).map { "\(row.group)\($0)" } }
    }

    private func target(_ model: TaskSelectionModel) -> [Int] {
        model.target.compactMap(ids.firstIndex(of:))
    }

    private func moves(_ model: TaskSelectionModel, _ directions: [TaskSelectionModel.Direction]) -> [String?] {
        directions.map { direction in
            model.moveHighlight(direction)
            return highlight(model)
        }
    }

    // MARK: Moving

    @Test func inAListTheHighlightGoesUpAndDownAcrossGroupsAndStopsAtTheEnds() {
        let model = model(.list, [group("a", [1, 2]), group("b", []), group("c", [3])])
        #expect(highlight(model) == nil)
        #expect(moves(model, [.down, .down, .down, .down]) == ["a1", "a2", "c3", "c3"])
        #expect(moves(model, [.up, .up, .up]) == ["a2", "a1", "a1"])
        #expect(moves(model, [.right, .left]) == ["a1", "a1"])
    }

    @Test func onABoardTheHighlightStaysInItsColumnAndGoesToTheNextOneThatHasTasks() {
        let model = model(.board, [group("a", [1, 2, 3]), group("b", []), group("c", [4, 5])])
        #expect(moves(model, [.down, .down, .down, .down]) == ["a1", "a2", "a3", "a3"])
        // Column c is shorter, so the highlight lands on its last Task.
        #expect(moves(model, [.right, .right]) == ["c5", "c5"])
        #expect(moves(model, [.up, .up, .left, .left]) == ["c4", "c4", "a1", "a1"])
    }

    /// Two columns and three swimlanes: a cell is named by its column and its swimlane.
    private func swimlanes(_ cells: [(String, Int, [Int])]) -> TaskSelectionModel {
        model(.board, cells.map { column, lane, tasks in
            TaskGroupRows(id: "\(column)\(lane)-", column: column, lane: lane, tasks: tasks.map { ids[$0] })
        })
    }

    @Test func onABoardWithSwimlanesUpAndDownGoThroughAllOfThem() {
        let model = swimlanes([("a", 0, [1, 2]), ("a", 2, [3]), ("b", 0, [4]), ("b", 1, [5])])
        #expect(moves(model, [.down, .down, .down, .down]) == ["a0-1", "a0-2", "a2-3", "a2-3"])
        #expect(moves(model, [.up, .up, .up]) == ["a0-2", "a0-1", "a0-1"])
    }

    @Test func leftAndRightStayInTheSwimlaneWhereItHasTasks() {
        let model = swimlanes([
            ("a", 0, [1, 2]), ("a", 2, [3]), ("b", 0, [4]), ("b", 1, [5, 6]), ("c", 2, [7])
        ])
        // Column b has nothing in the lowest swimlane, but c has.
        #expect(moves(model, [.down, .down, .down, .right, .left]) == ["a0-1", "a0-2", "a2-3", "c2-7", "a2-3"])
        // Nothing beside it at all: the closest swimlane of the next column.
        model.highlight(ids[6], in: "b1-")
        #expect(moves(model, [.right]) == ["c2-7"])
        model.highlight(ids[5], in: "b1-")
        #expect(moves(model, [.left]) == ["a0-2"])
    }

    @Test func upWithoutAHighlightStartsAtTheEndOfAList() {
        #expect(moves(model(.list, [group("a", [1, 2]), group("b", [3])]), [.up]) == ["b3"])
        #expect(moves(model(.list, []), [.down]) == [nil])
    }

    @Test func aTaskInTwoGroupsIsPassedInBoth() {
        let model = model(.list, [group("a", [1, 2]), group("b", [1])])
        #expect(moves(model, [.down, .down, .down, .up]) == ["a1", "a2", "b1", "a2"])
    }

    @Test func theMouseCanPutTheHighlightOnAShownTaskOnly() {
        let model = model(.list, [group("a", [1, 2])])
        model.highlight(ids[2], in: "a")
        #expect(highlight(model) == "a2")
        model.highlight(ids[2], in: "b")
        #expect(highlight(model) == "a2")
    }

    // MARK: Selecting

    @Test func anActionTargetsTheSelectionInShownOrderOtherwiseTheHighlight() {
        let model = model(.list, [group("a", [1, 2, 3])])
        #expect(target(model).isEmpty)
        moves(model, [.up]).forEach { #expect($0 == "a3") }
        #expect(target(model) == [3])

        model.toggleSelection()
        _ = moves(model, [.up, .up])
        model.toggleSelection()
        model.moveHighlight(.down)
        #expect(target(model) == [1, 3])

        model.highlight(ids[1], in: "a")
        model.toggleSelection()
        #expect(target(model) == [3])
    }

    @Test func aSelectedTaskIsSelectedInAllItsGroupsAndTargetedOnce() {
        let model = model(.list, [group("a", [1, 2]), group("b", [1])])
        model.highlight(ids[1], in: "b")
        model.toggleSelection()
        #expect(model.isSelected(ids[1]))
        #expect(target(model) == [1])
    }

    @Test func extendingSelectsEverythingFromTheLastSelectedTaskToTheHighlight() {
        let model = model(.list, [group("a", [1, 2]), group("b", [3, 4, 5])])
        model.highlight(ids[2], in: "a")
        model.toggleSelection()
        model.highlight(ids[4], in: "b")
        model.extendSelection()
        #expect(target(model) == [2, 3, 4])

        // Extending again from the same start replaces the range.
        model.highlight(ids[1], in: "a")
        model.extendSelection()
        #expect(target(model) == [1, 2])
    }

    @Test func extendingKeepsTasksSelectedBefore() {
        let model = model(.list, [group("a", [1, 2, 3, 4, 5])])
        model.highlight(ids[1], in: "a")
        model.toggleSelection()
        model.highlight(ids[3], in: "a")
        model.toggleSelection()
        model.highlight(ids[4], in: "a")
        model.extendSelection()
        #expect(target(model) == [1, 3, 4])
    }

    @Test func extendingWithNothingSelectedSelectsTheHighlight() {
        let model = model(.list, [group("a", [1, 2])])
        model.extendSelection()
        #expect(target(model).isEmpty)
        model.moveHighlight(.down)
        model.extendSelection()
        #expect(model.isSelected(ids[1]))
    }

    @Test func extendingStepByStepGrowsAndShrinksTheSelection() {
        let model = model(.list, [group("a", [1, 2]), group("b", [3, 4])])
        model.highlight(ids[2], in: "a")
        model.extendSelection(.down)
        #expect(target(model) == [2, 3])
        model.extendSelection(.down)
        model.extendSelection(.down)
        #expect(target(model) == [2, 3, 4])
        model.extendSelection(.up)
        #expect(target(model) == [2, 3])
        #expect(highlight(model) == "b3")
        model.extendSelection(.up)
        model.extendSelection(.up)
        #expect(target(model) == [1, 2])
    }

    @Test func extendingStepByStepStartsAtTheHighlightAfterItMovedAway() {
        let model = model(.list, [group("a", [1, 2, 3, 4, 5])])
        model.highlight(ids[1], in: "a")
        model.toggleSelection()
        model.highlight(ids[4], in: "a")
        model.extendSelection(.down)
        #expect(target(model) == [1, 4, 5])
    }

    @Test func selectAllAndClear() {
        let model = model(.board, [group("a", [1, 2]), group("b", [3, 1])])
        model.moveHighlight(.down)
        model.selectAll()
        #expect(target(model) == [1, 2, 3])

        #expect(model.clearSelection())
        #expect(!model.hasSelection)
        #expect(highlight(model) == "a1")
        // Nothing left to clear: Escape goes back.
        #expect(!model.clearSelection())
    }

    // MARK: The groups change

    @Test func theHighlightFollowsItsTaskToAnotherGroup() {
        let model = model(.board, [group("a", [1, 2]), group("b", [3])])
        model.highlight(ids[1], in: "a")
        model.show([group("a", [2]), group("b", [3, 1])], as: .board)
        #expect(highlight(model) == "b1")
    }

    @Test func theHighlightStaysInItsGroupWhileTheTaskIsThere() {
        let model = model(.list, [group("a", [1, 2]), group("b", [1])])
        model.highlight(ids[1], in: "b")
        model.show([group("a", [2, 1]), group("b", [4, 1])], as: .list)
        #expect(highlight(model) == "b1")
        model.show([group("a", [2, 1]), group("b", [4])], as: .list)
        #expect(highlight(model) == "a1")
    }

    @Test func whenTheHighlightedTaskDisappearsItsNeighborIsHighlighted() {
        let model = model(.list, [group("a", [1, 2, 3]), group("b", [4])])
        model.highlight(ids[2], in: "a")
        model.show([group("a", [1, 3]), group("b", [4])], as: .list)
        #expect(highlight(model) == "a3")
        // The last of its group: the one above it, not the next group's.
        model.show([group("a", [1]), group("b", [4])], as: .list)
        #expect(highlight(model) == "a1")
        // Its group is empty now.
        model.show([group("a", []), group("b", [4])], as: .list)
        #expect(highlight(model) == "b4")
        model.show([group("a", []), group("b", [])], as: .list)
        #expect(highlight(model) == nil)
    }

    @Test func aNeighborThatMovedAwayAtTheSameTimeIsPassedOver() {
        let model = model(.list, [group("a", [1, 2, 3, 4]), group("b", [])])
        model.highlight(ids[2], in: "a")
        model.show([group("a", [1, 4]), group("b", [3])], as: .list)
        #expect(highlight(model) == "a4")
    }

    @Test func anotherViewStartsWithoutHighlightAndSelection() {
        let model = model(.list, [group("a", [1, 2])])
        model.moveHighlight(.down)
        model.selectAll()
        model.show([group("a", [5, 6])], as: .list)
        #expect(highlight(model) == nil)
        #expect(!model.hasSelection)
    }

    @Test func switchingBetweenListAndBoardKeepsHighlightAndSelection() {
        let groups = [group("a", [1, 2]), group("b", [3])]
        let model = model(.list, groups)
        model.highlight(ids[2], in: "a")
        model.toggleSelection()
        model.show(groups, as: .board)
        #expect(highlight(model) == "a2")
        #expect(target(model) == [2])
        #expect(moves(model, [.down, .right]) == ["a2", "b3"])
    }

    @Test func theSelectionKeepsTasksThatMoveAndDropsThoseNoLongerShown() {
        let model = model(.list, [group("a", [1, 2, 3])])
        model.selectAll()
        model.show([group("a", [3]), group("b", [1, 4])], as: .list)
        #expect(target(model) == [3, 1])
        // A Task that comes back is not selected again.
        model.show([group("a", [3, 2]), group("b", [1, 4])], as: .list)
        #expect(target(model) == [3, 1])
    }

    @Test func extendingAfterTheStartDisappearedBeginsAtTheHighlight() {
        let model = model(.list, [group("a", [1, 2, 3, 4])])
        model.highlight(ids[1], in: "a")
        model.toggleSelection()
        model.show([group("a", [2, 3, 4])], as: .list)
        model.highlight(ids[3], in: "a")
        model.extendSelection()
        #expect(target(model) == [3])
    }

    @Test func extendingTakesTasksThatArrivedInBetween() {
        let model = model(.list, [group("a", [1, 2, 3])])
        model.highlight(ids[1], in: "a")
        model.toggleSelection()
        model.show([group("a", [1, 4, 2, 3])], as: .list)
        model.highlight(ids[2], in: "a")
        model.extendSelection()
        #expect(target(model) == [1, 4, 2])
    }

    // MARK: With the command layer

    @Test func aBulkChangeOfTheSelectionKeepsItAndIsUndoneInOneStep() async throws {
        let commands = makeCommandLayer()
        for title in ["One", "Two", "Three"] {
            _ = try await commands.execute(CreateTask(title: title), as: .user)
        }
        func board() async throws -> [TaskGroupRows] {
            try await commands.execute(ListTasks(.board()), as: .user).groups.map {
                TaskGroupRows(id: $0.id, tasks: $0.tasks.map(\.id))
            }
        }
        let model = TaskSelectionModel()
        model.show(try await board(), as: .board)
        model.moveHighlight(.down)
        model.extendSelection(.down)
        let chosen = model.target
        #expect(chosen.count == 2)

        let done = TaskFields(category: .completed)
        try await commands.execute(
            UpdateTasks(model.target.map { TaskUpdate(task: $0.uuidString, fields: done) }), as: .user)
        model.show(try await board(), as: .board)
        #expect(Set(model.target) == Set(chosen))
        #expect(model.highlight?.group == "status:\(Status.done.id)")

        try await commands.execute(UndoLastChange(), as: .user)
        model.show(try await board(), as: .board)
        #expect(model.target == chosen)
        #expect(model.highlight?.group == "status:\(Status.backlog.id)")
    }
}
