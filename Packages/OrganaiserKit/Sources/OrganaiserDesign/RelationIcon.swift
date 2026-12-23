import OrganaiserCore

extension TaskRelation.Kind {
    /// An SF Symbol. The words always stand beside it.
    public var systemImage: String {
        switch self {
        case .blockedBy: "xmark.octagon"
        case .blocks: "exclamationmark.octagon"
        case .duplicateOf, .duplicatedBy: "square.on.square"
        case .related: "arrow.left.arrow.right"
        }
    }
}
