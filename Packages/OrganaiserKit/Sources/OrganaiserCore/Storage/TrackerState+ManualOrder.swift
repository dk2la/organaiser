import Foundation

/// The last place in the Manual order; nil when it has to be looked up. It follows from the Tasks, so it makes no
/// difference between two states.
struct LastInOrder: Equatable, Sendable {
    var place: ManualOrder?

    static func == (lhs: LastInOrder, rhs: LastInOrder) -> Bool { true }
}

/// Where Tasks go in the Manual order. Closed Tasks and those in Trash keep their places in it too.
extension TrackerState {
    /// A place in the Manual order.
    enum OrderPosition {
        case top
        case bottom
        case after(Task)
        case before(Task)
    }

    /// Adds a Task that was just created, at the end, and returns it with its place.
    mutating func add(_ task: Task) -> Task {
        var task = task
        let last = lastInOrder.place ?? tasks.values.lazy.map(ManualOrder.init(of:)).max()
        if let last, ManualOrder(of: task).text <= last.text {
            task.manualOrder = OrderText.after(last.text, now: task.createdAt, for: task.id)
        }
        tasks[task.id] = task
        lastInOrder.place = ManualOrder(of: task)  // After the Tasks, whose change forgets it.
        return task
    }

    /// Puts the Tasks with these ids at `position`, in the order they have now. Only they change, and not at all
    /// when they are there already.
    mutating func place(_ ids: Set<Task.ID>, at position: OrderPosition, now: Date) {
        let others = tasks.values.filter { !ids.contains($0.id) }.map { ManualOrder(of: $0).text }
        var low: String?
        var high: String?
        switch position {
        case .top: high = others.min()
        case .bottom: low = others.max()
        case .after(let task):
            let anchor = ManualOrder(of: task).text
            (low, high) = (anchor, others.filter { $0 > anchor }.min())
        case .before(let task):
            let anchor = ManualOrder(of: task).text
            (low, high) = (others.filter { $0 < anchor }.max(), anchor)
        }

        let moved = ids.compactMap { tasks[$0] }.map(ManualOrder.init(of:)).sorted()
        let isThere = moved.allSatisfy { order in
            (low.map { $0 < order.text } ?? true) && (high.map { order.text < $0 } ?? true)
        }
        guard !isThere else { return }
        // Away from the neighbour that was asked for, so each of them goes next to the one before it.
        switch position {
        case .top, .before:
            for order in moved.reversed() { high = put(order.id, between: low, and: high, now: now) }
        case .bottom, .after:
            for order in moved { low = put(order.id, between: low, and: high, now: now) }
        }
    }

    /// Puts Tasks that just got another Status at the top of their new group.
    ///
    /// The order is one for the whole Tracker, so that means: right above the first other Task of the same Status
    /// category in any Project. They are then first in a view by Status and in one by Status category, and stay
    /// near their group in a view without groups. When they are above it already, or the group is empty, they
    /// stay where they are. So do closed Tasks: views show the latest closed first.
    mutating func placeAtTopOfGroup(_ ids: Set<Task.ID>, now: Date) {
        for (category, group) in Dictionary(grouping: ids, by: { tasks[$0].flatMap(status(of:))?.category }) {
            guard let category, !category.isClosed else { continue }
            let others = tasks.values.filter { task in
                !ids.contains(task.id) && !task.isInTrash && status(of: task)?.category == category
            }
            guard let first = others.min(by: { ManualOrder(of: $0) < ManualOrder(of: $1) }) else { continue }
            let top = ManualOrder(of: first)
            let areAbove = group.allSatisfy { tasks[$0].map { ManualOrder(of: $0) < top } ?? true }
            if !areAbove { place(Set(group), at: .before(first), now: now) }
        }
    }

    private mutating func put(_ id: Task.ID, between low: String?, and high: String?, now: Date) -> String? {
        let text: String? = switch (low, high) {
        case (let low?, let high?): OrderText.between(low, high, for: id)
        case (let low?, nil): OrderText.after(low, now: now, for: id)
        case (nil, let high?): OrderText.before(high, for: id)
        case (nil, nil): nil
        }
        tasks[id]?.manualOrder = text
        return text
    }
}
