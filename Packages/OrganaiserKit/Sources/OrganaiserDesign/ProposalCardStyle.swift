import OrganaiserCore

/// The badge a decided Proposal shows in place of its actions: green "Confirmed", neutral "Discarded".
public struct ProposalBadge: Hashable, Sendable {
    public var title: String
    /// Success for a confirmed Proposal, neutral for a discarded one.
    public var style: PillStyle

    public init(title: String, style: PillStyle) {
        self.title = title
        self.style = style
    }
}

/// How a Proposal card looks in its state (prototype `.pcard` and its state classes). Plain data.
public struct ProposalCardStyle: Hashable, Sendable {
    public var background: ColorRole
    public var border: ColorRole
    /// The whole card's opacity: a discarded Proposal fades out.
    public var opacity: Double
    public var badge: ProposalBadge?
    /// Confirm, Edit and Discard are offered only while the Proposal is pending.
    public var showsActions: Bool
    /// The last Confirm, Edit or Discard on this card failed; its message shows under the fields.
    public var showsError: Bool

    /// The error message's color (prototype `.perr`).
    public static let errorText = ColorRole.danger

    /// The card's look for a Proposal state; `hasError` when the user's last action on it failed.
    public static func style(state: ProposalState, hasError: Bool) -> ProposalCardStyle {
        switch state {
        case .pending:
            ProposalCardStyle(
                background: .card, border: hasError ? .danger : .separator, opacity: 1,
                badge: nil, showsActions: true, showsError: hasError)
        case .confirmed, .editedAndConfirmed:
            ProposalCardStyle(
                background: .proposalConfirmedBackground, border: .proposalConfirmed, opacity: 1,
                badge: ProposalBadge(
                    title: state == .confirmed ? "Confirmed" : "Edited and confirmed", style: .success),
                showsActions: false, showsError: false)
        case .discarded:
            ProposalCardStyle(
                background: .card, border: .separator, opacity: 0.45,
                badge: ProposalBadge(title: "Discarded", style: .neutral),
                showsActions: false, showsError: false)
        }
    }
}
