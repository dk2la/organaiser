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

    /// The board positions a Status other than Backlog and Done may take (0-based, in board order):
    /// after Backlog and before Done, in a board of `count` Statuses.
    static func movablePositions(count: Int) -> ClosedRange<Int> {
        1...max(1, count - 2)
    }

    /// Stores `ordered` as the board order, renumbering positions 0, 1, 2 …
    /// Only Statuses whose position changes are touched.
    mutating func setStatusOrder(_ ordered: [Status]) {
        for (position, status) in ordered.enumerated() where statuses[status.id]?.position != position {
            var status = status
            status.position = position
            statuses[status.id] = status
        }
    }
}
