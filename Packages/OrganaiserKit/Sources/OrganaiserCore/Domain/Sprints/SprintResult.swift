import Foundation

/// What a sprint contained when it ended and what became of it. The sprint rollover writes it, and corrects it only when
/// it learns more about that time, such as a Task finished on a device that was offline. What happens to the Tasks later
/// does not change it.
///
/// The Tasks themselves are not written: which sprint a Task is in now follows from `Task.sprintID` and the results
/// (`SprintIndex`). So the rollover never overwrites what another device did to a Task, and a Task that was changed
/// before the rollover can still be undone after it.
public struct SprintResult: Identifiable, Hashable, Codable, Sendable {
    /// The id of the sprint, derived from its Project and its number.
    public let id: Sprint.ID
    public let projectID: Project.ID
    public let number: Int
    public internal(set) var startDay: Day
    public internal(set) var endDay: Day
    /// When a device recorded it: the first time one was active after the end of the sprint.
    public internal(set) var recordedAt: Date
    /// Whether the amounts are points of estimates; otherwise each Task counts as 1.
    public internal(set) var isInPoints: Bool
    /// The Tasks of the sprint, in no particular order; some may be deleted by now.
    public internal(set) var tasks: [SprintTask]

    public init(
        number: Int, projectID: Project.ID, startDay: Day, endDay: Day, recordedAt: Date, isInPoints: Bool,
        tasks: [SprintTask]
    ) {
        id = Sprint.id(number, of: projectID)
        self.number = number
        self.projectID = projectID
        self.startDay = startDay
        self.endDay = endDay
        self.recordedAt = recordedAt
        self.isInPoints = isInPoints
        self.tasks = tasks
    }
}

/// A Task in the result of a sprint.
public struct SprintTask: Identifiable, Hashable, Codable, Sendable {
    public let id: Task.ID
    /// How much it counted for, in points or as 1.
    public var amount: Int
    /// An outcome that only a later version knows is kept.
    public var outcome: Choice<SprintOutcome>
    /// Whether it was in a Status of the category Started, for one that was not finished.
    public var wasStarted: Bool

    public init(id: Task.ID, amount: Int, outcome: SprintOutcome, wasStarted: Bool = false) {
        self.id = id
        self.amount = amount
        self.outcome = Choice(outcome)
        self.wasStarted = wasStarted
    }
}

/// What became of a Task at the end of a sprint. The raw values are stored: never change them.
public enum SprintOutcome: String, Hashable, Codable, Sendable, CaseIterable {
    case completed
    case canceled
    /// It was open and went on to the next sprint.
    case rolledOver
    /// It was in Backlog: it is in no sprint any more.
    case left
}

/// What a sprint adds up to, in points where the Project uses estimates and in Tasks otherwise. Canceled Tasks do not
/// count.
public struct SprintNumbers: Hashable, Codable, Sendable {
    /// Everything in the sprint.
    public var scope: Int
    /// What is started and not completed yet.
    public var started: Int
    public var completed: Int
    public var isInPoints: Bool

    public init(scope: Int, started: Int, completed: Int, isInPoints: Bool = false) {
        self.scope = scope
        self.started = started
        self.completed = completed
        self.isInPoints = isInPoints
    }
}
