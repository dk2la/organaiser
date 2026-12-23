import OrganaiserCore

extension SprintPhase {
    /// An SF Symbol: running, still to come, or over.
    public var systemImage: String {
        switch self {
        case .past: "backward.end.circle"
        case .current: "play.circle"
        case .upcoming: "forward.circle"
        }
    }
}
