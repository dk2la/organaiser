/// The Tasks the user drags over the open list or board.
struct TaskDrag {
    /// In the order shown.
    let tasks: [Task]
    /// The label of the group the drag began in: the Tasks lose it when they go to the group of another label.
    let label: String?
    /// What the command layer said about the parts the drag was over, by the id of the part.
    var verdicts: [GroupPart.ID: Verdict] = [:]

    enum Verdict: Hashable {
        /// The answer is on its way.
        case pending
        case accepted
        case refused(String)
    }
}

/// What the pointer is over while Tasks are dragged.
public struct DropArea: Hashable, Sendable {
    public enum Spot: Hashable, Sendable {
        case header
        case row(Task.ID)
        /// The rest of the part, such as the empty end of a column.
        case rest
    }

    public let part: GroupPart
    public let spot: Spot

    public init(_ part: GroupPart, _ spot: Spot) {
        self.part = part
        self.spot = spot
    }

    /// Two states of the same place on the screen are the same area, also when its Tasks changed meanwhile.
    public static func == (left: DropArea, right: DropArea) -> Bool {
        left.part.id == right.part.id && left.spot == right.spot
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(part.id)
        hasher.combine(spot)
    }
}

/// What the list or board shows about the drop that would happen now.
public struct DropMark: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// The Tasks land above this row.
        case above(Task.ID)
        /// They land below this row, the last one.
        case below(Task.ID)
        /// They land in this part, which has no rows.
        case first
        /// They get into this part; the ordering of the view decides where.
        case anywhere
        /// This part does not take them, and why.
        case refused(String)
    }

    /// Where the pointer is.
    public let area: DropArea
    public let kind: Kind

    /// Whether a line shows at the edge of this row, which is in `part`: `.above` or `.below` it, or nil.
    public func isLine(_ line: Kind, in part: GroupPart) -> Bool { area.part.id == part.id && kind == line }

    /// Whether the whole of `part` lights up, because the ordering of the view decides the place in it.
    public func fills(_ part: GroupPart) -> Bool { area.part.id == part.id && kind == .anywhere }

    /// Whether the header of `part` lights up: also when the pointer is over it, as the line below may be out of sight.
    public func highlightsHeader(of part: GroupPart) -> Bool {
        fills(part) || area.part.id == part.id && area.spot == .header && refusal(of: part) == nil
    }

    /// Why `part` does not take the Tasks.
    public func refusal(of part: GroupPart) -> String? {
        guard area.part.id == part.id, case .refused(let reason) = kind else { return nil }
        return reason
    }
}
