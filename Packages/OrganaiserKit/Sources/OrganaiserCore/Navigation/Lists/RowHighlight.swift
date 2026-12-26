/// The row of a plain list that the keys act on. None is highlighted until the user moves or clicks. When the row goes
/// away, the one that takes its place is highlighted, so that the user can go on.
struct RowHighlight<ID: Hashable> {
    private(set) var id: ID?
    private var index = 0

    mutating func set(_ id: ID?, in ids: [ID]) {
        self.id = id
        index = id.flatMap(ids.firstIndex) ?? 0
    }

    mutating func move(by step: Int, in ids: [ID]) {
        guard !ids.isEmpty else { return set(nil, in: ids) }
        let start = id == nil ? (step > 0 ? -1 : ids.count) : index
        set(ids[min(max(start + step, 0), ids.count - 1)], in: ids)
    }

    /// Call it when the rows changed.
    mutating func follow(_ ids: [ID]) {
        guard let id else { return }
        if let place = ids.firstIndex(of: id) { index = place } else { move(by: 0, in: ids) }
    }
}
