/// Why an open Task is in the Today list. The cases are in the order of the groups, the most urgent first; a Task
/// is in the first that fits. The raw values are stored in Saved views: never change them.
public enum TodayGroup: String, Hashable, Codable, Sendable, CaseIterable {
    /// The Deadline has passed.
    case overdue
    case dueToday
    /// The Planned date is today or has passed.
    case planned
    /// The Task is in a Status of the category Started.
    case started

    var name: String {
        switch self {
        case .overdue: "Overdue"
        case .dueToday: "Due today"
        case .planned: "Planned for today"
        case .started: "Started"
        }
    }

    /// The group of a Task in `category`; nil when it is not in the Today list. Closed Tasks never are.
    init?(of task: Task, in category: StatusCategory, today: Day) {
        if category.isClosed { return nil }
        if let deadline = task.deadline, deadline < today {
            self = .overdue
        } else if task.deadline == today {
            self = .dueToday
        } else if let planned = task.plannedDate, planned <= today {
            self = .planned
        } else if category == .started {
            self = .started
        } else {
            return nil
        }
    }
}
