import OrganaiserCore

public extension PillContent {
    /// The Status as a pill: neutral, green in the category Completed.
    static func status(_ status: Status) -> PillContent {
        PillContent(text: status.name, style: status.category == .completed ? .success : .neutral)
    }
}
