import Foundation
import Observation
@testable import OrganaiserCore
import Testing

/// The highlight finds the next row without going through all of them. It has to be the one that a list of all rows
/// has there.
@MainActor
struct HighlightRowsTests {
    private typealias Row = TaskSelectionModel.Row

    private static func groups() -> [TaskGroupRows] {
        (0..<Int.random(in: 1...6)).map { group in
            TaskGroupRows(
                id: "\(group)", column: "\(group % 3)", lane: group / 3,
                tasks: (0..<max(0, Int.random(in: -3...5))).map { _ in UUID() })
        }
    }

    @Test(arguments: [ViewLayout.list, .board]) func upAndDownGoThroughAllRows(layout: ViewLayout) throws {
        for _ in 0..<300 {
            let selection = TaskSelectionModel()
            let groups = Self.groups()
            selection.show(groups, as: layout)
            let all = groups.flatMap { group in group.tasks.map { Row(group: group.id, task: $0) } }
            guard let start = all.randomElement() else {
                selection.moveHighlight(.down)
                #expect(selection.highlight == nil)
                continue
            }
            selection.highlight(start.task, in: start.group)
            let column = groups.first { $0.id == start.group }?.column
            let rows = groups.filter { layout == .list || $0.column == column }.flatMap { group in
                group.tasks.map { Row(group: group.id, task: $0) }
            }
            var index = try #require(rows.firstIndex(of: start))
            for _ in 0..<12 {
                let around = selection.rows(aroundHighlight: -2, 1)
                #expect(around == (index - 2...index + 1).map { rows.indices.contains($0) ? rows[$0] : nil })
                let isUp = Bool.random()
                selection.moveHighlight(isUp ? .up : .down)
                index = min(max(index + (isUp ? -1 : 1), 0), rows.count - 1)
                #expect(selection.highlight == rows[index])
                #expect(all.filter(selection.isHighlighted) == [rows[index]])
            }
        }
    }

    @Test func theFirstMoveStartsAtAnEnd() {
        for layout in [ViewLayout.list, .board] {
            let groups = Self.groups()
            let rows = groups.flatMap { group in group.tasks.map { Row(group: group.id, task: $0) } }
            let (up, down) = (TaskSelectionModel(), TaskSelectionModel()) // swiftlint:disable:this identifier_name
            up.show(groups, as: layout)
            up.moveHighlight(.up)
            #expect(up.highlight == (layout == .list ? rows.last : rows.first))
            down.show(groups, as: layout)
            down.moveHighlight(.down)
            #expect(down.highlight == rows.first)
        }
    }

    /// A row on the screen is drawn again only when it gets or loses the highlight.
    @Test func onlyTheRowsThatChangeAreToldSo() {
        let selection = TaskSelectionModel()
        let tasks = (0..<4).map { _ in UUID() }
        selection.show([TaskGroupRows(id: "A", tasks: tasks)], as: .list)
        selection.moveHighlight(.down)
        let told = Told()
        for (index, task) in tasks.enumerated() {
            withObservationTracking {
                _ = selection.isHighlighted(Row(group: "A", task: task))
            } onChange: {
                MainActor.assumeIsolated { told.rows.append(index) }
            }
        }
        selection.moveHighlight(.down)
        #expect(told.rows == [0, 1])
    }

    @MainActor
    private final class Told {
        var rows: [Int] = []
    }
}
