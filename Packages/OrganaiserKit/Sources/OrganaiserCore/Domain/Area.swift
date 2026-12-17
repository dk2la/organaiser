/// A top-level part of the app, shown as a sidebar item on the Mac and a tab on the iPhone.
public enum Area: String, CaseIterable, Identifiable, Sendable {
    case calendar
    case tracker
    case notes
    case capture
    case activityLog
    case trash

    public var id: String { rawValue }

    /// The name shown in the sidebar or tab bar.
    public var title: String {
        switch self {
        case .calendar: "Calendar"
        case .tracker: "Tracker"
        case .notes: "Notes"
        case .capture: "Capture"
        case .activityLog: "Activity log"
        case .trash: "Trash"
        }
    }

    /// The SF Symbol shown next to the title.
    public var systemImage: String {
        switch self {
        case .calendar: "calendar"
        case .tracker: "checklist"
        case .notes: "note.text"
        case .capture: "waveform"
        case .activityLog: "clock.arrow.circlepath"
        case .trash: "trash"
        }
    }
}
