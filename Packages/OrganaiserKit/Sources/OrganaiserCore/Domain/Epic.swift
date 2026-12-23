import Foundation

/// A larger piece of work that gathers Tasks of one Project, with milestones as its stages. It is not a Task: it has
/// no Task key and no Status, but a state of its own.
public struct Epic: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    /// Unique in the Project (case-insensitive), except when two devices made the same one while offline.
    public var name: String
    /// The Project whose Tasks can be in the epic. An epic stays in its Project.
    public let projectID: Project.ID
    /// What the epic is about; nil when there is nothing.
    public var description: String?
    /// nil = no priority.
    public var priority: Priority?
    public var state: EpicState
    /// The day the work starts or started; nil until it is set or the epic goes In Progress.
    public var startDay: Day?
    /// The day the epic should be completed by; nil = none.
    public var targetDay: Day?
    /// The place among the epics of the Project, as the text of `ManualOrder`.
    public internal(set) var manualOrder: String
    public let createdAt: Date

    public init(
        id: UUID, name: String, projectID: Project.ID, description: String? = nil, priority: Priority? = nil,
        state: EpicState = .backlog, startDay: Day? = nil, targetDay: Day? = nil, manualOrder: String, createdAt: Date
    ) {
        self.id = id
        self.name = name
        self.projectID = projectID
        self.description = description
        self.priority = priority
        self.state = state
        self.startDay = startDay
        self.targetDay = targetDay
        self.manualOrder = manualOrder
        self.createdAt = createdAt
    }

    /// Puts the epic in `state`. One that goes In Progress without a start day starts `today`.
    mutating func enter(_ state: EpicState, today: Day) {
        if state == .inProgress, self.state != .inProgress, startDay == nil { startDay = today }
        self.state = state
    }
}

/// How far an epic is. The user sets it; it does not follow from the Tasks. The raw values are stored.
public enum EpicState: String, Hashable, Codable, Sendable, CaseIterable, ArgumentSchemaProviding {
    case backlog
    case planned
    case inProgress
    case completed
    case canceled

    /// The name shown to the user, e.g. "In Progress".
    public var name: String {
        switch self {
        case .backlog: "Backlog"
        case .planned: "Planned"
        case .inProgress: "In Progress"
        case .completed: "Completed"
        case .canceled: "Canceled"
        }
    }

    public var isClosed: Bool { self == .completed || self == .canceled }
}

/// A stage of an epic.
public struct Milestone: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    /// Unique in the epic (case-insensitive), except when two devices made the same one while offline.
    public var name: String
    /// The epic it is a stage of; it can move to another one of the same Project.
    public internal(set) var epicID: Epic.ID
    /// nil when there is none.
    public var description: String?
    /// The day the stage should be reached; nil = none.
    public var day: Day?
    /// The place among the milestones of the epic, as the text of `ManualOrder`.
    public internal(set) var manualOrder: String
    public let createdAt: Date

    public init(
        id: UUID, name: String, epicID: Epic.ID, description: String? = nil, day: Day? = nil, manualOrder: String,
        createdAt: Date
    ) {
        self.id = id
        self.name = name
        self.epicID = epicID
        self.description = description
        self.day = day
        self.manualOrder = manualOrder
        self.createdAt = createdAt
    }
}

/// What rows and groups show of an epic. Without the description, which can be long.
public struct EpicSummary: Identifiable, Hashable, Codable, Sendable {
    public var id: Epic.ID
    public var name: String
    public var state: EpicState
    public var projectID: Project.ID

    init(_ epic: Epic) {
        (id, name, state, projectID) = (epic.id, epic.name, epic.state, epic.projectID)
    }
}

/// What rows and groups show of a milestone.
public struct MilestoneSummary: Identifiable, Hashable, Codable, Sendable {
    public var id: Milestone.ID
    public var name: String
    public var epicID: Epic.ID

    init(_ milestone: Milestone) {
        (id, name, epicID) = (milestone.id, milestone.name, milestone.epicID)
    }
}

/// An epic with its milestones and how much of its work is done.
public struct EpicDetails: Hashable, Codable, Sendable, Identifiable {
    public var epic: Epic
    /// nil while the epic has no Tasks that count.
    public var progress: TaskProgress?
    /// In order.
    public var milestones: [MilestoneDetails]

    public var id: Epic.ID { epic.id }
}

/// A milestone and how much of its work is done.
public struct MilestoneDetails: Hashable, Codable, Sendable, Identifiable {
    public var milestone: Milestone
    /// nil while the milestone has no Tasks that count.
    public var progress: TaskProgress?

    public var id: Milestone.ID { milestone.id }
}
