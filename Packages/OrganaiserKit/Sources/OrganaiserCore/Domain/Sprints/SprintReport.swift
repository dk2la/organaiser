import Foundation

/// How a sprint goes, or how one that is over went: the numbers of its graph.
public struct SprintReport: Hashable, Codable, Sendable {
    public var sprint: Sprint
    /// Whether every number here is in estimate points; otherwise they are Tasks.
    public var isInPoints: Bool
    /// What the sprint adds up to now, or for a past one at its end: the same as in the list of sprints. nil when it
    /// has no Tasks that count.
    public var numbers: SprintNumbers?
    /// What it added up to the moment it started; nil for an upcoming one.
    public var start: SprintNumbers?
    /// Every day of the sprint; empty for an upcoming one.
    public var days: [SprintDay]
    /// How much was completed in the sprints before; only for an upcoming one, and nil until there is one to go by.
    public var capacity: SprintCapacity?
    /// What became of the Tasks of a past sprint; nil when it had none.
    public var outcome: SprintOutcomes?
}

/// One day in the graph of a sprint.
public struct SprintDay: Hashable, Codable, Sendable, Identifiable {
    public var day: Day
    /// What the sprint added up to at the end of the day, or so far today; nil for a day to come.
    public var numbers: SprintNumbers?
    /// How much would be completed by the end of the day if the work were spread evenly over the working days.
    public var target: Double

    public var id: Day { day }
}

/// How much fits into a sprint, judged by the ones before.
public struct SprintCapacity: Hashable, Codable, Sendable {
    /// What was completed on average, rounded.
    public var amount: Int
    public var isInPoints: Bool
    /// The sprints it comes from, latest first: three, or fewer while there are no more.
    public var basis: [CompletedSprint]
}

/// What one past sprint completed.
public struct CompletedSprint: Hashable, Codable, Sendable {
    public var number: Int
    public var completed: Int
}

/// How many Tasks of a past sprint ended in which way, whether or not the Project uses estimates.
public struct SprintOutcomes: Hashable, Codable, Sendable {
    public var completed: Int
    public var canceled: Int
    /// Went on to the next sprint.
    public var rolledOver: Int
    /// Were in Backlog and left the sprint.
    public var left: Int
}

extension SprintOutcomes {
    init?(_ result: SprintResult?) {
        guard let result, !result.tasks.isEmpty else { return nil }
        func count(_ outcome: SprintOutcome) -> Int { result.tasks.count { $0.outcome.known == outcome } }
        self.init(
            completed: count(.completed), canceled: count(.canceled), rolledOver: count(.rolledOver),
            left: count(.left))
    }
}
