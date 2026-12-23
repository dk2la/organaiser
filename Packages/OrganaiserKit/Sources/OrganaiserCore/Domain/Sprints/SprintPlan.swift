import Foundation

/// When the sprints of a Project are, and how Tasks get into them. There is one per Project that ever used sprints.
///
/// It is a record beside the Project, so renaming the Project on one device and changing the sprints on another do not
/// overwrite each other. It keeps every rhythm the Project had: from that every device works out the same sprints, past
/// ones too, without a record per sprint, and a new rhythm can only change sprints that have not started.
public struct SprintPlan: Identifiable, Hashable, Codable, Sendable {
    /// Derived from the Project, so that switching sprints on on two devices makes one plan.
    public let id: UUID
    public let projectID: Project.ID
    /// The rhythms by the numbers of their sprints, without gaps.
    public internal(set) var rhythms: [SprintRhythm]
    public internal(set) var upcomingSprints: Int
    public internal(set) var addsStarted: Bool
    public internal(set) var addsCompleted: Bool

    public init(
        projectID: Project.ID, rhythms: [SprintRhythm], upcomingSprints: Int = SprintPlan.defaultUpcoming,
        addsStarted: Bool = false, addsCompleted: Bool = false
    ) {
        id = Sprint.planID(of: projectID)
        self.projectID = projectID
        self.rhythms = rhythms
        self.upcomingSprints = upcomingSprints
        self.addsStarted = addsStarted
        self.addsCompleted = addsCompleted
    }

    public static let weeksAllowed = 1...8
    public static let cooldownAllowed = 0...3
    public static let upcomingAllowed = 1...15
    static let defaultWeeks = 2
    public static let defaultUpcoming = 2

    /// Whether the Project uses sprints now.
    public var isOn: Bool { rhythms.last.map { $0.lastNumber == nil } ?? false }

    /// nil when there is no rhythm.
    var settings: SprintSettings? {
        rhythms.last.map { rhythm in
            SprintSettings(
                isOn: isOn, weeks: rhythm.weeks, startDay: rhythm.startDay, cooldownWeeks: rhythm.cooldownWeeks,
                upcomingSprints: upcomingSprints, addsStarted: addsStarted, addsCompleted: addsCompleted,
                timeZone: rhythm.timeZone)
        }
    }
}

/// Sprints that follow each other in the same way, from one number to another.
public struct SprintRhythm: Hashable, Codable, Sendable {
    public var firstNumber: Int
    /// The number of its last sprint; nil while it goes on.
    public var lastNumber: Int?
    /// The day its first sprint starts.
    public var firstDay: Day
    public var weeks: Int
    /// The weeks after each sprint before the next one starts.
    public var cooldownWeeks: Int
    /// The identifier of the time zone in which its days begin.
    public var timeZone: String
    /// When sprints were switched off, which ended the last sprint; nil when another rhythm followed at once.
    public var stoppedAt: Date?

    public init(
        firstNumber: Int, lastNumber: Int? = nil, firstDay: Day, weeks: Int, cooldownWeeks: Int, timeZone: String,
        stoppedAt: Date? = nil
    ) {
        self.firstNumber = firstNumber
        self.lastNumber = lastNumber
        self.firstDay = firstDay
        self.weeks = weeks
        self.cooldownWeeks = cooldownWeeks
        self.timeZone = timeZone
        self.stoppedAt = stoppedAt
    }

    var zone: TimeZone { TimeZone(identifier: timeZone) ?? .gmt }
    var startDay: Weekday { Weekday.allCases[firstDay.daysAfterMonday] }

    /// At least a week whatever is stored, so that sprints always go on.
    var lengthInDays: Int { max(weeks, 1) * 7 }

    func startDay(of number: Int) -> Day {
        firstDay.adding(days: (number - firstNumber) * (lengthInDays + max(cooldownWeeks, 0) * 7))
    }
}

extension Day {
    /// This day, or the next one that is `weekday`.
    func next(_ weekday: Weekday) -> Day {
        let place = Weekday.allCases.firstIndex(of: weekday) ?? 0
        return adding(days: (place - daysAfterMonday + 7) % 7)
    }
}

// MARK: - Changing it

extension SprintPlan {
    /// Lets the sprints that have not started at `now` follow each other in another way. When sprints were off, they go
    /// on with the next number.
    mutating func setRhythm(weeks: Int, startDay: Weekday, cooldownWeeks: Int, timeZone: TimeZone, at now: Date) {
        let started = SprintTimeline(self, now: now).entries.last { $0.startsAt <= now }
        let today = Day(containing: now, in: timeZone)
        var earliest = today
        if let started {
            let pause = rhythms.last?.stoppedAt == nil ? cooldownWeeks * 7 : 0
            earliest = max(today, started.sprint.endDay.adding(days: 1 + pause))
        }
        keepRhythms(through: started?.sprint.number ?? 0)
        rhythms.append(SprintRhythm(
            firstNumber: (started?.sprint.number ?? 0) + 1, firstDay: earliest.next(startDay), weeks: weeks,
            cooldownWeeks: cooldownWeeks, timeZone: timeZone.identifier))
    }

    /// Switches sprints off: the current one ends now, and there are no more. One that started today does not count.
    /// The last rhythm stays, even without a sprint of its own: it has the settings for switching on again.
    mutating func stop(at now: Date) {
        let last = SprintTimeline(self, now: now).entries.last { entry in
            entry.startsAt <= now && entry.sprint.startDay < Day(containing: now, in: entry.zone)
        }
        guard var rhythm = rhythms.popLast() else { return }
        rhythm.lastNumber = last?.sprint.number ?? 0
        rhythm.stoppedAt = now
        rhythms.append(rhythm)
    }

    private mutating func keepRhythms(through number: Int) {
        // One that was stopped has no more to come, and says when that was.
        rhythms.removeAll { $0.firstNumber > number && $0.stoppedAt == nil }
        guard let last = rhythms.indices.last else { return }
        rhythms[last].lastNumber = min(rhythms[last].lastNumber ?? number, number)
    }
}
