import OrganaiserCore

/// How a Status shows as an icon: the shape stands for the category, so it can be read without color.
/// Plain data; `StatusIcon` draws it.
public struct StatusMark: Hashable, Sendable {
    public enum Shape: Hashable, Sendable {
        /// Backlog.
        case dashedCircle
        /// Unstarted.
        case circle
        /// Started: a circle filled clockwise from the top by a share between 0 and 1.
        case pie(Double)
        /// Completed: a full circle with a checkmark.
        case checkmark
        /// Canceled: a full circle with a cross.
        case cross
    }

    public var shape: Shape
    public var color: ColorRole
    /// The name of the Status, or of the category in views across Projects.
    public var name: String

    public init(shape: Shape, color: ColorRole, name: String) {
        self.shape = shape
        self.color = color
        self.name = name
    }

    /// The mark of a whole category, for views across Projects.
    public init(_ category: StatusCategory) {
        self.init(category, name: category.name, fill: 0.5)
    }

    /// The mark of `status`. The Started Statuses of its set fill the circle in equal steps, in their order:
    /// the only one is half full, two are a third and two thirds full.
    /// - Parameter statuses: the Statuses of the set; those of other sets do not count.
    public init(_ status: Status, in statuses: some Sequence<Status>) {
        let started = statuses
            .filter { $0.category == .started && $0.projectID == status.projectID }
            .sorted { $0.position < $1.position }
        let index = started.firstIndex { $0.id == status.id }
        let fill = index.map { Double($0 + 1) / Double(started.count + 1) } ?? 0.5
        self.init(status.category, name: status.name, fill: fill)
    }

    private init(_ category: StatusCategory, name: String, fill: Double) {
        switch category {
        case .backlog: self.init(shape: .dashedCircle, color: .trackerStatusIdle, name: name)
        case .unstarted: self.init(shape: .circle, color: .trackerStatusIdle, name: name)
        case .started: self.init(shape: .pie(fill), color: .trackerStatusStarted, name: name)
        case .completed: self.init(shape: .checkmark, color: .trackerStatusCompleted, name: name)
        case .canceled: self.init(shape: .cross, color: .trackerStatusIdle, name: name)
        }
    }
}
