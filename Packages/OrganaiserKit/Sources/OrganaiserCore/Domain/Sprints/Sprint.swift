import Foundation

/// A stretch of weeks for which a Project plans Tasks. It is worked out from the `SprintPlan` of the Project and never
/// stored: what stays of one that is over is its `SprintResult`.
public struct Sprint: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public let projectID: Project.ID
    /// From 1; a Project never uses a number twice.
    public let number: Int
    /// "Sprint 4".
    public let name: String
    public let startDay: Day
    /// The last day of the sprint.
    public let endDay: Day
    public let phase: SprintPhase

    init(number: Int, of projectID: Project.ID, from startDay: Day, to endDay: Day, phase: SprintPhase) {
        id = Self.id(number, of: projectID)
        self.projectID = projectID
        self.number = number
        name = Self.name(number)
        self.startDay = startDay
        self.endDay = endDay
        self.phase = phase
    }

    /// Its days, e.g. "Dec 14 – 27".
    public func dates(in locale: Locale) -> String { startDay.name(through: endDay, in: locale) }

    /// The day that matters now, for narrow places: "until Dec 27", or "from Dec 28" for one that has not started.
    public func nextDate(in locale: Locale) -> String {
        phase == .upcoming
            ? "from \(startDay.monthAndDay(in: locale))" : "until \(endDay.monthAndDay(in: locale))"
    }

    public static func name(_ number: Int) -> String { "Sprint \(number)" }

    /// The id of the sprint: the same on every device. Stored Tasks depend on it, so it must never change.
    static func id(_ number: Int, of projectID: Project.ID) -> UUID {
        UUID(derivedFrom: [projectID, fixedID("5350", number)])
    }

    /// The id of the Activity log entry that tells the end of the sprint, so two devices do not make two.
    static func rolloverEntryID(of sprint: UUID) -> ActivityEntry.ID {
        UUID(derivedFrom: [sprint, fixedID("524F", 0)])
    }

    static func planID(of projectID: Project.ID) -> SprintPlan.ID {
        UUID(derivedFrom: [projectID, fixedID("504C", 0)])
    }

    /// Unlike the fixed ids of Statuses, from which ids of a Project are derived too.
    private static func fixedID(_ kind: String, _ number: Int) -> UUID {
        // swiftlint:disable:next force_unwrapping
        UUID(uuidString: "00000000-0000-0000-\(kind)-" + String(format: "%012d", number))!
    }
}

public enum SprintPhase: String, Hashable, Codable, Sendable, CaseIterable {
    case past
    case current
    case upcoming
}

/// How a Project plans in sprints.
public struct SprintSettings: Hashable, Codable, Sendable {
    /// While it is off nothing shows sprints but the list of those that are over; what the Tasks had is kept.
    public var isOn: Bool
    /// How long a sprint is.
    public var weeks: Int
    /// The weekday on which sprints start.
    public var startDay: Weekday
    /// The weeks between two sprints; 0 for none.
    public var cooldownWeeks: Int
    /// How many sprints after the current one can be planned.
    public var upcomingSprints: Int
    /// Whether a Task without a sprint joins the current one when it is started, or when it is completed.
    public var addsStarted: Bool
    public var addsCompleted: Bool
    /// The time zone in which the days of the sprints to come begin, so that one ends at the same moment everywhere.
    public var timeZone: String

    public init(
        isOn: Bool, weeks: Int, startDay: Weekday, cooldownWeeks: Int, upcomingSprints: Int, addsStarted: Bool,
        addsCompleted: Bool, timeZone: String
    ) {
        self.isOn = isOn
        self.weeks = weeks
        self.startDay = startDay
        self.cooldownWeeks = cooldownWeeks
        self.upcomingSprints = upcomingSprints
        self.addsStarted = addsStarted
        self.addsCompleted = addsCompleted
        self.timeZone = timeZone
    }
}
