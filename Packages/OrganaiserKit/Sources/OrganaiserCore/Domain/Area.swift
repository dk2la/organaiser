/// A top-level part of the app, shown as a sidebar item on the Mac and a tab on the iPhone.
public enum Area: String, CaseIterable, Identifiable, Sendable {
    case notes
    case calendar
    case tracker
    case capture
    case activityLog
    case trash

    public var id: String { rawValue }

    /// The Areas with their own tab on the iPhone. With the "More" tab (the other Areas and the settings)
    /// the tab bar has at most five items, so iOS never hides a tab under its own "More".
    public static let iPhoneTabs: [Area] = [.calendar, .tracker, .notes, .capture]

    /// The Areas the iPhone lists under its "More" tab.
    public static var iPhoneMore: [Area] { allCases.filter { !iPhoneTabs.contains($0) } }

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
