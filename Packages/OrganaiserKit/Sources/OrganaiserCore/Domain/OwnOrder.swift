import Foundation

/// Something the user puts in order among others of its kind, each with the text of its place (see `OrderText`):
/// moving one changes only that one.
protocol OwnOrdered {
    var id: UUID { get }
    var createdAt: Date { get }
    var manualOrder: String { get }
}

extension Epic: OwnOrdered {}
extension Milestone: OwnOrdered {}

extension Sequence where Element: OwnOrdered {
    /// By place; the same place falls back to creation time and id.
    func inOwnOrder() -> [Element] {
        sorted {
            if $0.manualOrder != $1.manualOrder { return $0.manualOrder < $1.manualOrder }
            // Rarely needed, and writing an id as text takes longer than the rest.
            return ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString)
        }
    }
}

extension OrderText {
    /// The text that puts `id` at `position` among `others`, which are in order and do not include it.
    static func place(_ id: UUID, at position: Int, among others: [some OwnOrdered], now: Date) -> String {
        guard position < others.count else { return after(others.last?.manualOrder ?? "", now: now, for: id) }
        let next = others[position].manualOrder
        return position == 0 ? before(next, for: id) : between(others[position - 1].manualOrder, next, for: id)
    }
}
