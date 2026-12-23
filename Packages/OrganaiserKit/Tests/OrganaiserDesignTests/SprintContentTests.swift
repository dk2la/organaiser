import Foundation
@testable import OrganaiserCore
@testable import OrganaiserDesign
import Testing

/// How a sprint looks in the sidebar and among the properties of a Task.
struct SprintContentTests {
    private func sprint(_ phase: SprintPhase) -> Sprint {
        Sprint(
            number: 4, of: UUID(), from: Day(year: 2026, month: 12, day: 14), to: Day(year: 2026, month: 12, day: 27),
            phase: phase)
    }

    @Test func theSidebarSaysWhenTheSprintEndsOrStarts() {
        let content = TrackerSidebarContent.sprint(sprint(.current), in: Fixtures.locale)
        #expect(content.title == "Sprint 4")
        #expect(content.detail == "until Dec 27")
        #expect(content.sentence == "Sprint 4, until Dec 27")
        #expect(TrackerSidebarContent.sprint(sprint(.upcoming), in: Fixtures.locale).detail == "from Dec 14")
        #expect(content.systemImage != TrackerSidebarContent.sprint(sprint(.upcoming), in: Fixtures.locale).systemImage)
    }

    @Test func aTaskNamesItsSprintAndVoiceOverReadsItsDays() throws {
        let content = try #require(TaskPropertyContent(
            .sprint, of: TaskPropertyValues(status: Status.defaults[0], sprint: sprint(.upcoming)),
            in: Status.defaults, on: Fixtures.calendarDay))
        #expect(content.text == "Sprint 4")
        #expect(content.spoken == "Sprint: Sprint 4, Dec 14 – 27")
        #expect(content.icon == .symbol("forward.circle"))
    }

    @Test func aRowAFilterAndAGroupShowTheStateOfTheSprintToo() {
        #expect(TaskPropertyIcon(PropertyIcon.sprint(.past)) == .symbol("backward.end.circle"))
        #expect(TaskPropertyIcon(PropertyIcon.sprint(.upcoming)) == .symbol("forward.circle"))
        // Where no sprint is known, the property has the icon of the current one.
        #expect(TaskPropertyIcon(PropertyIcon.property(.sprint)) == .symbol("play.circle"))
    }
}
