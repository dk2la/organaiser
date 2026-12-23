/// How the board marks a Task by its Deadline.
public enum DeadlineMark: String, Hashable, Codable, Sendable {
    /// The Deadline day has passed.
    case overdue
    /// The Deadline is today or within the next `deadlineSoonDays` days.
    case deadlineSoon

    /// How many days after today still count as "Deadline soon".
    public static let deadlineSoonDays = 2

    /// The mark for a Task with `deadline` on `today`; nil when there is no Deadline or it is further away.
    /// Closed (completed or canceled) Tasks are never marked: the caller passes `isClosed`.
    public static func mark(deadline: Day?, today: Day, isClosed: Bool) -> DeadlineMark? {
        guard let deadline, !isClosed else { return nil }
        if deadline < today { return .overdue }
        if deadline <= today.adding(days: deadlineSoonDays) { return .deadlineSoon }
        return nil
    }
}
