import OrganaiserCore

/// How a pull request shows as an icon, in the colors GitHub uses. The shape differs too, so that it can be read
/// without color.
public struct PullRequestMark: Hashable, Sendable {
    public let symbol: String
    public let color: ColorRole
    /// The state in words.
    public let name: String

    /// A link of any kind.
    public init(_ link: GitHubLink) {
        guard link.kind.known == .commit else {
            self.init(link.state.known)
            return
        }
        let isMerged = link.state.known == .merged
        self.init(
            symbol: isMerged ? "arrow.triangle.merge" : "arrow.up.circle",
            color: isMerged ? .trackerLabelPurple : .trackerLabelGreen,
            name: isMerged ? "On the default branch" : "Pushed")
    }

    private init(symbol: String, color: ColorRole, name: String) {
        self.symbol = symbol
        self.color = color
        self.name = name
    }

    /// - Parameter state: nil for one that only a later version of Organaiser knows.
    public init(_ state: GitHubLink.State?) {
        name = state?.name ?? "Open"
        switch state {
        case .draft: (symbol, color) = ("arrow.triangle.branch", .trackerTextSecondary)
        case .open, .reviewRequested, nil: (symbol, color) = ("arrow.triangle.pull", .trackerLabelGreen)
        case .readyForMerge: (symbol, color) = ("checkmark.circle", .trackerLabelGreen)
        case .merged: (symbol, color) = ("arrow.triangle.merge", .trackerLabelPurple)
        case .closed: (symbol, color) = ("xmark.circle", .trackerLabelRed)
        }
    }
}
