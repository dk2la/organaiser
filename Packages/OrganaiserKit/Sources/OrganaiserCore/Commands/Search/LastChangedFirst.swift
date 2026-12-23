import Foundation

/// The order of Tasks that a search finds equally good: the one changed last first, and those changed at the same
/// moment by Task key, so that the same search always gives the same list.
struct LastChangedFirst {
    private let changes: [Task.ID: Date]

    init(_ state: TrackerState) {
        changes = state.log.lastChanges
    }

    func isBefore(_ lhs: Task, _ rhs: Task) -> Bool {
        let left = changes[lhs.id] ?? lhs.createdAt, right = changes[rhs.id] ?? rhs.createdAt
        return left != right ? left > right : lhs.key < rhs.key
    }
}
