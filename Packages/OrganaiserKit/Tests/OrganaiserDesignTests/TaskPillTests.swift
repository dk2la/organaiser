import Foundation
import OrganaiserCore
import OrganaiserDesign
import Testing

/// Planned date, Checklist, Scheduled, Status and Project pills.
struct TaskPillTests {
    @Test(arguments: [
        (0, "Planned Today"), (1, "Planned Tomorrow"), (-1, "Planned Yesterday"), (4, "Planned Fri, Dec 18")
    ])
    func plannedDateIsTheBluePill(offset: Int, text: String) throws {
        let pill = try #require(PillContent.planned(Fixtures.day(offset), isClosed: false, on: Fixtures.calendarDay))

        #expect(pill == PillContent(text: text, style: .planned))
    }

    @Test func noPlannedDateOrADoneTaskShowsNoPlannedPill() {
        #expect(PillContent.planned(nil, isClosed: false, on: Fixtures.calendarDay) == nil)
        #expect(PillContent.planned(Fixtures.today, isClosed: true, on: Fixtures.calendarDay) == nil)
    }

    @Test(arguments: [Fixtures.backlog, Fixtures.toDo, Fixtures.canceled])
    func aStatusIsANeutralPill(status: Status) {
        #expect(PillContent.status(status) == PillContent(text: status.name, style: .neutral))
    }

    @Test func theDoneStatusIsTheGreenPill() {
        #expect(PillContent.status(Fixtures.done) == PillContent(text: "Done", style: .success))
    }

    @Test func aProjectIsANeutralPillWithItsName() {
        let expected = PillContent(text: "Organaiser", style: .neutral, systemImage: "folder")

        #expect(PillContent.project(Fixtures.project) == expected)
    }

    @Test func aTaskWithoutAProjectIsUntriaged() {
        #expect(PillContent.project(nil) == PillContent(text: "Untriaged", style: .neutral))
    }

    @Test func checklistProgressIsANeutralPill() {
        let pill = PillContent.checklist(ChecklistProgress(done: 2, total: 3))

        #expect(pill == PillContent(
            text: "2/3",
            style: .neutral,
            systemImage: "checklist",
            accessibilityLabel: "Checklist 2 of 3 done"
        ))
    }

    @Test func aScheduledTaskHasTheScheduledPill() {
        #expect(PillContent.scheduled == PillContent(text: "Scheduled", style: .neutral, systemImage: "calendar"))
    }
}
