/// The colors of a pill, from the prototype's `.pill` variants. Plain data: a background and a text role,
/// each with a light and a dark value in `ColorPalette`.
public enum PillStyle: String, CaseIterable, Hashable, Sendable {
    /// Deadline far away, Checklist count, Scheduled, Status, Project, You.
    case neutral
    /// Overdue Deadline (red).
    case overdue
    /// Deadline within two days, queued Capture (orange).
    case dueSoon
    /// Planned date, transcribed Capture (blue).
    case planned
    /// Done, confirmed Proposal, processed Capture (green).
    case success
    /// Agent Actor, Recurring Event, made from a Capture (purple).
    case agent

    public var background: ColorRole {
        switch self {
        case .neutral: .pillNeutralBackground
        case .overdue: .pillOverdueBackground
        case .dueSoon: .pillDueSoonBackground
        case .planned: .pillPlannedBackground
        case .success: .pillSuccessBackground
        case .agent: .pillAgentBackground
        }
    }

    public var text: ColorRole {
        switch self {
        case .neutral: .pillNeutralText
        case .overdue: .pillOverdueText
        case .dueSoon: .pillDueSoonText
        case .planned: .pillPlannedText
        case .success: .pillSuccessText
        case .agent: .pillAgentText
        }
    }
}
