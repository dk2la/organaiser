/// Whoever made a change: the user or an Agent.
public enum Actor: Hashable, Codable, Sendable {
    /// The user, by hand or by confirming a Proposal.
    case user
    /// An Agent (e.g. Claude over MCP), with the client name when it is known.
    case agent(name: String?)
}
