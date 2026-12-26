import Observation

/// One group of the shown view with its Tasks in order: a section of the list or a column of the board, or one part
/// of it when the groups are divided again.
/// A Task may be in several groups, e.g. when grouped by label, but only once in each.
public struct TaskGroupRows: Hashable, Sendable, Identifiable {
    /// Names the group; it stays the same while the view is refreshed.
    public let id: String
    /// The column of a board it is in. Its parts, one per swimlane, stand below each other.
    public let column: String
    /// Which swimlane of the board it is in, counted from the top.
    public let lane: Int
    public var tasks: [Task.ID]

    /// - Parameter column: nil for a group that is a column itself.
    public init(id: String, column: String? = nil, lane: Int = 0, tasks: [Task.ID]) {
        self.id = id
        self.column = column ?? id
        self.lane = lane
        self.tasks = tasks
    }
}

/// Which Task of a list or board is highlighted and which are selected. The view calls `show(_:as:)` whenever
/// its groups change; keys and the mouse move the highlight and change the selection; an action applies to
/// `target`. The highlight is one row, the selection is Tasks: a selected Task is selected in all its groups.
@MainActor
@Observable
public final class TaskSelectionModel {
    public enum Direction: Hashable, Sendable {
        case up, down, left, right // swiftlint:disable:this identifier_name
    }

    /// A Task's place in one of its groups.
    public struct Row: Hashable, Sendable {
        public let group: TaskGroupRows.ID
        public let task: Task.ID

        public init(group: TaskGroupRows.ID, task: Task.ID) {
            self.group = group
            self.task = task
        }
    }

    /// Whether one row is highlighted, for the view of that row alone.
    @MainActor
    @Observable
    fileprivate final class Mark {
        var isHighlighted: Bool

        init(isHighlighted: Bool) { self.isHighlighted = isHighlighted }
    }

    /// A stretch of selected rows: from `start` to `end`, on top of the Tasks selected before it.
    private struct Range {
        let start: Row
        var end: Row
        var selectedBefore: Set<Task.ID>
    }

    public private(set) var groups: [TaskGroupRows] = []
    public private(set) var layout: ViewLayout = .list
    public private(set) var highlight: Row? {
        didSet {
            guard highlight != oldValue else { return }
            highlighted = highlight
            oldValue.map { marks[$0]?.isHighlighted = false }
            highlight.map { marks[$0]?.isHighlighted = true }
        }
    }
    /// The same, for `isHighlighted`: whoever reads this hears nothing of its changes.
    @ObservationIgnored private var highlighted: Row?
    /// Those of the rows that were on the screen.
    @ObservationIgnored private var marks: [Row: Mark] = [:]
    private var selected: Set<Task.ID> = []
    private var range: Range?

    public init() {}

    public var hasSelection: Bool { !selected.isEmpty }
    public var selectedCount: Int { selected.count }

    public func isSelected(_ task: Task.ID) -> Bool {
        selected.contains(task)
    }

    /// The same as asking `highlight`, but a view that does this is drawn again only when it is about its own row.
    /// Moving the highlight then changes two rows on the screen instead of all.
    public func isHighlighted(_ row: Row) -> Bool {
        let mark = marks[row] ?? Mark(isHighlighted: highlighted == row)
        marks[row] = mark
        return mark.isHighlighted
    }

    /// The Tasks an action applies to, in the order shown: the selected ones, otherwise the highlighted one.
    public var target: [Task.ID] {
        guard hasSelection else { return highlight.map { [$0.task] } ?? [] }
        var seen: Set<Task.ID> = []
        return groups.flatMap(\.tasks).filter { selected.contains($0) && seen.insert($0).inserted }
    }

    // MARK: The highlight

    /// Moves the highlight by one row. In a list it goes on into the next group; on a board it stays in its
    /// column, through all swimlanes, and left and right go to the nearest column that has Tasks: in the same
    /// swimlane, or in the closest one when there is none. It stops at the ends.
    public func moveHighlight(_ direction: Direction) {
        guard let current = highlight, let place = place(of: current) else {
            let isLast = direction == .up && layout == .list
            let group = isLast ? groups.last { !$0.tasks.isEmpty } : groups.first { !$0.tasks.isEmpty }
            highlight = group.flatMap { row(isLast ? $0.tasks.count - 1 : 0, in: $0) }
            return
        }
        switch (layout, direction) {
        case (.list, .left), (.list, .right):
            break
        case (_, .up):
            highlight = row(place, movedBy: -1) ?? current
        case (_, .down):
            highlight = row(place, movedBy: 1) ?? current
        case (.board, .left):
            highlight = nearest(to: place, in: groups[..<place.group].reversed()) ?? current
        case (.board, .right):
            highlight = nearest(to: place, in: Array(groups[(place.group + 1)...])) ?? current
        }
    }

    /// Highlights this row, e.g. the one under the mouse. Does nothing when it is not shown.
    public func highlight(_ task: Task.ID, in group: TaskGroupRows.ID) {
        let row = Row(group: group, task: task)
        if place(of: row) != nil { highlight = row }
    }

    // MARK: The selection

    /// Selects the highlighted Task, or takes it out of the selection.
    public func toggleSelection() {
        guard let highlight else { return }
        if selected.remove(highlight.task) == nil {
            range = Range(start: highlight, end: highlight, selectedBefore: selected)
            selected.insert(highlight.task)
        } else {
            range = nil
        }
    }

    /// Selects everything from the Task selected last to the highlighted one. Extending again from the same
    /// start replaces the stretch, so it can also shrink.
    public func extendSelection() {
        guard let highlight else { return }
        var range = self.range ?? Range(start: highlight, end: highlight, selectedBefore: selected)
        range.end = highlight
        self.range = range
        selected = range.selectedBefore.union(tasks(from: range.start, to: range.end))
    }

    /// Moves the highlight and extends the selection to it. Starts at the highlighted Task, unless the
    /// highlight is still where the last extension ended.
    public func extendSelection(_ direction: Direction) {
        if range?.end != highlight { range = nil }
        if range == nil, let highlight {
            range = Range(start: highlight, end: highlight, selectedBefore: selected)
        }
        moveHighlight(direction)
        extendSelection()
    }

    /// Selects every shown Task.
    public func selectAll() {
        selected = Set(groups.flatMap(\.tasks))
        range = nil
    }

    /// Clears the selection and keeps the highlight. False when nothing was selected: Escape then goes back.
    @discardableResult
    public func clearSelection() -> Bool {
        guard hasSelection else { return false }
        selected = []
        range = nil
        return true
    }

    // MARK: The groups change

    /// Takes over the groups as they are shown now. The highlight follows its Task to another group; when the
    /// Task is gone, the nearest row of its group is highlighted, or else of the view. Tasks that are no
    /// longer shown leave the selection, so an action never changes a Task the user cannot see.
    public func show(_ groups: [TaskGroupRows], as layout: ViewLayout) {
        let oldRows = rows
        self.groups = groups
        self.layout = layout
        let newRows = rows
        let shown = Set(newRows.map(\.task))
        if let highlight {
            self.highlight = Self.row(for: highlight, among: oldRows, in: newRows)
        }
        selected.formIntersection(shown)
        range?.selectedBefore.formIntersection(shown)
        if let start = range?.start, place(of: start) == nil { range = nil }
    }

    /// The row to highlight in `newRows` for one that was highlighted in `oldRows`.
    private static func row(for old: Row, among oldRows: [Row], in newRows: [Row]) -> Row? {
        let shown = Set(newRows)
        if shown.contains(old) { return old }
        if let moved = newRows.first(where: { $0.task == old.task }) { return moved }
        let after = oldRows.drop { $0 != old }.filter(shown.contains)
        let before = oldRows.prefix { $0 != old }.reversed().filter(shown.contains)
        return after.first { $0.group == old.group } ?? before.first { $0.group == old.group }
            ?? after.first ?? before.first
    }

    // MARK: Rows

    /// Every row in the order shown, group by group.
    private var rows: [Row] {
        groups.flatMap { group in group.tasks.map { Row(group: group.id, task: $0) } }
    }

    private func place(of row: Row) -> (group: Int, row: Int)? {
        guard let group = groups.firstIndex(where: { $0.id == row.group }),
              let index = groups[group].tasks.firstIndex(of: row.task) else { return nil }
        return (group, index)
    }

    /// The rows around the highlighted one, those that moving up and down goes through: from `first` before it to
    /// `last` after it. nil for those beyond the ends.
    func rows(aroundHighlight first: Int, _ last: Int) -> [Row?] {
        guard let place = highlight.flatMap(place(of:)) else { return [] }
        return (first...last).map { row(place, movedBy: $0) }
    }

    /// The row so many below `place`, or above it: in a list also in other groups, on a board only in its column.
    private func row(_ place: (group: Int, row: Int), movedBy count: Int) -> Row? {
        let column = groups[place.group].column
        var (group, index) = (place.group, place.row + count)
        while !groups[group].tasks.indices.contains(index) {
            let isAbove = index < 0
            if !isAbove { index -= groups[group].tasks.count }
            repeat {
                group += isAbove ? -1 : 1
                guard groups.indices.contains(group) else { return nil }
            } while layout == .board && groups[group].column != column
            if isAbove { index += groups[group].tasks.count }
        }
        return row(index, in: groups[group])
    }

    private func row(_ index: Int, in group: TaskGroupRows) -> Row? {
        group.tasks.indices.contains(index) ? Row(group: group.id, task: group.tasks[index]) : nil
    }

    /// The row beside `place` in one of `others`, which are ordered by how far away their column is.
    private func nearest(to place: (group: Int, row: Int), in others: [TaskGroupRows]) -> Row? {
        let current = groups[place.group]
        let others = others.filter { $0.column != current.column && !$0.tasks.isEmpty }
        if let beside = others.first(where: { $0.lane == current.lane }) {
            return row(min(place.row, beside.tasks.count - 1), in: beside)
        }
        let nearest = others.filter { $0.column == others.first?.column }
            .min { (abs($0.lane - current.lane), $0.lane) < (abs($1.lane - current.lane), $1.lane) }
        return nearest.flatMap { row($0.lane < current.lane ? $0.tasks.count - 1 : 0, in: $0) }
    }

    /// The Tasks between two rows, both included, whichever comes first.
    private func tasks(from start: Row, to end: Row) -> [Task.ID] {
        let rows = rows
        guard let first = rows.firstIndex(of: start), let last = rows.firstIndex(of: end) else { return [] }
        return rows[min(first, last)...max(first, last)].map(\.task)
    }
}
