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

    /// The Mac's sidebar has no room for the words; the icon and the dash tell an end from a start.
    @Test func whereThereIsLittleRoomTheDateStaysAndTheWordsGo() {
        let current = TrackerSidebarContent.sprint(sprint(.current), in: Fixtures.locale)
        #expect(current.labels(on: .iPhone).map(\.detail) == ["until Dec 27", "– Dec 27", "Dec 27", "Dec 27"])
        #expect(current.labels(on: .mac).map(\.detail) == ["– Dec 27", "Dec 27", "Dec 27"])
        #expect(current.labels(on: .mac).map(\.title) == ["Sprint 4", "Sprint 4", "4"])
        let upcoming = TrackerSidebarContent.sprint(sprint(.upcoming), in: Locale(identifier: "en_GB"))
        #expect(upcoming.labels(on: .mac).first?.detail == "14 Dec –")
        #expect(TrackerSidebarContent.allTasks().labels(on: .mac).map(\.title) == ["All Tasks"])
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
