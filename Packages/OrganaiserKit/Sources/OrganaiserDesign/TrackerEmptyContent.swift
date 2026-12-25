import OrganaiserCore

/// What a view of the Tracker says when it has no Tasks to show. Plain data.
public struct TrackerEmptyContent: Hashable, Sendable {
    public var title: String
    public var systemImage: String
    public var message: String
    /// Whether a new Task would show in the view. A sprint that is over takes none.
    public var offersNewTask: Bool

    /// - Parameters:
    ///   - sprint: the state of the sprint the view shows, if known.
    ///   - hasFilter: the user's own filter may be what leaves nothing.
    ///   - hiddenClosedCount: how many Tasks were completed or canceled too long ago to show.
    public init(
        view: TrackerViewID, sprint: SprintPhase? = nil, hasFilter: Bool = false, hiddenClosedCount: Int = 0
    ) {
        offersNewTask = sprint != .past
        systemImage = sprint?.systemImage ?? TrackerSidebarContent.view(view, projects: []).systemImage
        if hasFilter {
            title = "No matching Tasks"
            message = switch hiddenClosedCount {
            case 0: "No Task of this view passes the filter."
            case 1: "Only 1 Task passes the filter. It is closed and not shown."
            default: "\(hiddenClosedCount) Tasks pass the filter. They are closed and not shown."
            }
        } else if view == .today {
            title = "Nothing for today"
            message = "Tasks appear here when they are due, planned for today or started."
        } else if sprint == .past {
            title = "No Tasks"
            message = "Nothing was finished in this sprint."
        } else {
            title = "No Tasks"
            message = switch hiddenClosedCount {
            case 0: "Tasks you create here appear in this list."
            case 1: "1 Task was closed a while ago and is not shown."
            default: "\(hiddenClosedCount) Tasks were closed a while ago and are not shown."
            }
        }
    }
}
