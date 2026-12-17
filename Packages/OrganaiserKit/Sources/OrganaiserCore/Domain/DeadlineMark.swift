/// How the board marks a Task by its Deadline.
public enum DeadlineMark: String, Hashable, Codable, Sendable {
    /// The Deadline day has passed.
    case overdue
    /// The Deadline is today or within the next `deadlineSoonDays` days.
    case deadlineSoon

    /// How many days after today still count as "Deadline soon".
    public static let deadlineSoonDays = 2

    /// The mark for a Task with `deadline` on `today`; nil when there is no Deadline or it is further away.
    /// Done Tasks are never marked: the caller passes `isDone`.
    public static func mark(deadline: Day?, today: Day, isDone: Bool) -> DeadlineMark? {
        guard let deadline, !isDone else { return nil }
        if deadline < today { return .overdue }
        if deadline <= today.adding(days: deadlineSoonDays) { return .deadlineSoon }
        return nil
    }
}
