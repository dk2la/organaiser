import OrganaiserCore

/// How an issue on GitHub shows as an icon, in the colors GitHub uses. The shape differs too, so that it can be read
/// without color.
public struct IssueMark: Hashable, Sendable {
    public let symbol: String
    public let color: ColorRole
    /// The state in words.
    public let name: String

    /// - Parameter state: nil for one that only a later version of Organaiser knows.
    public init(_ state: GitHubIssueLink.State?) {
        switch state {
        case .open, nil: (symbol, color, name) = ("smallcircle.filled.circle", .trackerLabelGreen, "Open")
        case .completed: (symbol, color, name) = ("checkmark.circle", .trackerLabelPurple, "Completed")
        case .notPlanned: (symbol, color, name) = ("slash.circle", .trackerTextSecondary, "Closed as not planned")
        }
    }
}
