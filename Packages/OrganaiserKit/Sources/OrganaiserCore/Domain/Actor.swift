/// Whoever made a change: the user, an Agent, or the app itself by a rule.
public enum Actor: Hashable, Codable, Sendable {
    /// The user, by hand or by confirming a Proposal.
    case user
    /// An Agent (e.g. Claude over MCP), with the client name when it is known.
    case agent(name: String?)
    /// The app, following a rule rather than a command somebody gave. What follows directly from a command
    /// belongs to that command and its Actor.
    case automatic(rule: AutomaticRule)
}

/// A rule by which the app changes data on its own.
///
/// It is stored as its name, so a version that does not know the rule yet still says which one it was.
/// Never change the name of a rule.
public struct AutomaticRule: RawRepresentable, Hashable, Codable, Sendable {
    /// Unfinished Tasks of a sprint that ended go to the next one.
    public static let sprintRollover = AutomaticRule(rawValue: "Sprint rollover")
    /// Tasks follow the pull requests and issues linked to them.
    public static let gitHub = AutomaticRule(rawValue: "GitHub")

    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    /// The name shown to the user.
    public var name: String { rawValue }
}
