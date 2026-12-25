import Foundation
import OrganaiserCore
import OrganaiserDesign

/// Fixed "today" for the design mappings: Monday 14 December 2026 in Moscow, dates written in US English.
enum Fixtures {
    static let timeZone = TimeZone(identifier: "Europe/Moscow")!  // swiftlint:disable:this force_unwrapping
    static let locale = Locale(identifier: "en_US")
    static let today = Day(year: 2026, month: 12, day: 14)

    static func day(_ offset: Int) -> Day { today.adding(days: offset) }

    static let backlog = Status.defaults[0]
    static let toDo = Status.defaults[1]
    static let done = Status.defaults[3]
    static let canceled = Status.defaults[4]

    static let project = Project(id: UUID(), name: "Organaiser", key: "ORG", createdAt: Date(timeIntervalSince1970: 0))

    static func task(
        key: TaskKey = TaskKey(prefix: "ORG", number: 12),
        title: String = "Design the Proposal review sheet",
        priority: Priority? = nil,
        deadline: Day? = nil,
        plannedDate: Day? = nil,
        aliases: [TaskKey]? = nil,
        checklist: [ChecklistItem]? = nil,
        eventLinks: [EventLink]? = nil
    ) -> OrganaiserCore.Task {
        OrganaiserCore.Task(
            id: UUID(),
            key: key,
            title: title,
            statusID: toDo.id,
            createdAt: Date(timeIntervalSince1970: 0),
            priority: priority,
            deadline: deadline,
            plannedDate: plannedDate,
            aliases: aliases,
            checklist: checklist,
            eventLinks: eventLinks
        )
    }
}

extension Fixtures {
    /// Today with the time zone and locale dates are written in.
    static let calendarDay = RelativeDays(today: today, timeZone: timeZone, locale: locale)
}
