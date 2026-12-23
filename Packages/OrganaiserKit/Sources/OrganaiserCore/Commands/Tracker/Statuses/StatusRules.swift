import Foundation

extension TrackerState {
    /// The Status with `id`, or a validation error on `field` that tells how to find a valid one.
    func status(withID id: Status.ID, field: String = "statusID") throws(CommandError) -> Status {
        guard let status = statuses[id] else {
            throw .validation(
                field: field,
                message: "There is no Status with the id \(id.uuidString). List the Statuses to see their ids."
            )
        }
        return status
    }

    /// `name` trimmed, or a validation error when it is empty or another Status already has it
    /// (case-insensitive). `excluding` is the Status being renamed.
    func validatedStatusName(_ name: String, excluding: Status.ID? = nil) throws(CommandError) -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw .validation(field: "name", message: "A Status needs a name.") }
        let taken = statuses.values.contains {
            $0.id != excluding && $0.name.caseInsensitiveCompare(name) == .orderedSame
        }
        guard !taken else {
            throw .validation(field: "name", message: "There is already a Status named “\(name)”.")
        }
        return name
    }

    /// The first other Status in the category of `status`, or an error when it is the only one there.
    func otherStatus(inCategoryOf status: Status) throws(CommandError) -> Status {
        guard let other = statuses(in: status.category).first(where: { $0.id != status.id }) else {
            throw .onlyStatusInCategory(name: status.name, category: status.category)
        }
        return other
    }

    static func checkStatusPosition(_ position: Int, in allowed: ClosedRange<Int>) throws(CommandError) {
        guard !allowed.contains(position) else { return }
        throw .validation(
            field: "position",
            message: allowed.upperBound == 0
                ? "The Status is the only one in its category, so its position is 0."
                : "Use a position from 0 to \(allowed.upperBound): the place within the category of the Status."
        )
    }

    /// Stores `ordered`, the Statuses of one category, as their order, renumbering positions 0, 1, 2 …
    /// Only Statuses whose position changes are touched, and nothing when they already are in this order.
    mutating func setStatusOrder(_ ordered: [Status]) {
        guard let category = ordered.first?.category, statuses(in: category).map(\.id) != ordered.map(\.id) else {
            return
        }
        for (position, status) in ordered.enumerated() where status.position != position {
            statuses[status.id]?.position = position
        }
    }
}
