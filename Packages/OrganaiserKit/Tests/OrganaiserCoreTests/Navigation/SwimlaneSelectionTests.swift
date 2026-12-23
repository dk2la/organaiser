import Foundation
import OrganaiserCore
import Testing

/// The highlight on a board with swimlanes.
@MainActor
struct SwimlaneSelectionTests {
    private let ids = (0..<10).map { _ in UUID() }

    /// The highlighted row as "a1": the group and the Task.
    private func highlight(_ model: TaskSelectionModel) -> String? {
        model.highlight.flatMap { row in ids.firstIndex(of: row.task).map { "\(row.group)\($0)" } }
    }

    private func moves(_ model: TaskSelectionModel, _ directions: [TaskSelectionModel.Direction]) -> [String?] {
        directions.map { direction in
            model.moveHighlight(direction)
            return highlight(model)
        }
    }

    /// Two columns and three swimlanes: a cell is named by its column and its swimlane.
    private func swimlanes(_ cells: KeyValuePairs<String, [Int]>) -> TaskSelectionModel {
        let model = TaskSelectionModel()
        model.show(cells.map { cell, tasks in
            TaskGroupRows(
                id: "\(cell)-", column: String(cell.prefix(1)), lane: Int(cell.suffix(1)) ?? 0,
                tasks: tasks.map { ids[$0] })
        }, as: .board)
        return model
    }

    @Test func onABoardWithSwimlanesUpAndDownGoThroughAllOfThem() {
        let model = swimlanes(["a0": [1, 2], "a2": [3], "b0": [4], "b1": [5]])
        #expect(moves(model, [.down, .down, .down, .down]) == ["a0-1", "a0-2", "a2-3", "a2-3"])
        #expect(moves(model, [.up, .up, .up]) == ["a0-2", "a0-1", "a0-1"])
    }

    @Test func leftAndRightStayInTheSwimlaneWhereItHasTasks() {
        let model = swimlanes([
            "a0": [1, 2], "a2": [3], "b0": [4], "b1": [5, 6], "c2": [7]
        ])
        // Column b has nothing in the lowest swimlane, but c has.
        #expect(moves(model, [.down, .down, .down, .right, .left]) == ["a0-1", "a0-2", "a2-3", "c2-7", "a2-3"])
        // Nothing beside it at all: the closest swimlane of the next column.
        model.highlight(ids[6], in: "b1-")
        #expect(moves(model, [.right]) == ["c2-7"])
        model.highlight(ids[5], in: "b1-")
        #expect(moves(model, [.left]) == ["a0-2"])
    }
}
