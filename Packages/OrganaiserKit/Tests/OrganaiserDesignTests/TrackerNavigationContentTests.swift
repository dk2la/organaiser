import OrganaiserCore
import OrganaiserDesign
import Testing

/// Group headers and sidebar rows of the Tracker: name, icon and count.
struct TrackerNavigationContentTests {
    @Test func aStatusGroupShowsItsIconAndName() {
        let mark = StatusMark(Fixtures.toDo, in: Status.defaults)
        let header = TrackerGroupHeaderContent(status: mark, count: 4)

        #expect(header.name == "To Do")
        #expect(header.icon == .status(mark))
        #expect(header.sentence == "To Do, 4 Tasks")
    }

    @Test func aPriorityGroupShowsItsIconAndName() {
        let header = TrackerGroupHeaderContent(priority: .noPriority, count: 1)

        #expect(header.name == "No priority")
        #expect(header.icon == .priority(.noPriority))
        #expect(header.sentence == "No priority, 1 Task")
    }

    @Test func anEmptyGroupSaysSo() {
        #expect(TrackerGroupHeaderContent(name: "Overdue", count: 0).sentence == "Overdue, no Tasks")
    }

    @Test func theBuiltInEntriesHaveNamesAndDistinctIcons() {
        let entries = [
            TrackerSidebarContent.today(), .allTasks(), .withoutProject(), .project(Fixtures.project)
        ]

        #expect(entries.map(\.title) == ["Today", "All Tasks", "No Project", "Organaiser"])
        #expect(Set(entries.map(\.systemImage)).count == entries.count)
    }

    @Test func aSidebarRowReadsItsCount() {
        #expect(TrackerSidebarContent.today(count: 5).sentence == "Today, 5 Tasks")
        #expect(TrackerSidebarContent.allTasks().sentence == "All Tasks")
    }
}
