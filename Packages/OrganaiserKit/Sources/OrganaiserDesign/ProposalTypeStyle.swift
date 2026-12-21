import OrganaiserCore

/// How a Proposal's type looks on its card: the tint of the card's left edge, the symbol and the name
/// next to it (prototype `.pcard.t-*` and the type chips).
public struct ProposalTypeStyle: Hashable, Sendable {
    public var tint: ColorRole
    public var symbol: String
    public var label: String

    public init(tint: ColorRole, symbol: String, label: String) {
        self.tint = tint
        self.symbol = symbol
        self.label = label
    }
}

public extension ProposalType {
    /// The type's tint, symbol and name on a Proposal card.
    var style: ProposalTypeStyle {
        switch self {
        case .task: ProposalTypeStyle(tint: .proposalTask, symbol: "checklist", label: "Task")
        case .event: ProposalTypeStyle(tint: .proposalEvent, symbol: "calendar", label: "Event")
        case .note: ProposalTypeStyle(tint: .proposalNote, symbol: "note.text", label: "Note")
        case .project: ProposalTypeStyle(tint: .proposalProject, symbol: "folder", label: "New Project")
        }
    }
}
