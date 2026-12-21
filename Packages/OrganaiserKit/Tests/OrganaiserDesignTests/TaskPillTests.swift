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
        let pill = try #require(TaskPill.planned(Fixtures.day(offset), isDone: false, on: Fixtures.calendarDay))

        #expect(pill == TaskPill(text: text, style: .planned))
    }

    @Test func noPlannedDateOrADoneTaskShowsNoPlannedPill() {
        #expect(TaskPill.planned(nil, isDone: false, on: Fixtures.calendarDay) == nil)
        #expect(TaskPill.planned(Fixtures.today, isDone: true, on: Fixtures.calendarDay) == nil)
    }

    @Test(arguments: [Fixtures.backlog, Fixtures.toDo])
    func aStatusIsANeutralPill(status: Status) {
        #expect(TaskPill.status(status) == TaskPill(text: status.name, style: .neutral))
    }

    @Test func theDoneStatusIsTheGreenPill() {
        #expect(TaskPill.status(Fixtures.done) == TaskPill(text: "Done", style: .success))
    }

    @Test func aProjectIsANeutralPillWithItsName() {
        let expected = TaskPill(text: "Organaiser", style: .neutral, systemImage: "folder")

        #expect(TaskPill.project(Fixtures.project) == expected)
    }

    @Test func aTaskWithoutAProjectIsUntriaged() {
        #expect(TaskPill.project(nil) == TaskPill(text: "Untriaged", style: .neutral))
    }

    @Test func checklistProgressIsANeutralPill() {
        let pill = TaskPill.checklist(ChecklistProgress(done: 2, total: 3))

        #expect(pill == TaskPill(
            text: "2/3",
            style: .neutral,
            systemImage: "checklist",
            accessibilityLabel: "Checklist 2 of 3 done"
        ))
    }

    @Test func aScheduledTaskHasTheScheduledPill() {
        #expect(TaskPill.scheduled == TaskPill(text: "Scheduled", style: .neutral, systemImage: "calendar"))
    }
}
