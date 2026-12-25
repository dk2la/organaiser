#if canImport(AppKit)
import AppKit
#endif
import Foundation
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

    @Test func aGroupWithOneTaskReadsIt() {
        let header = TrackerGroupHeaderContent(name: "No priority", icon: .priority(.noPriority), count: 1)

        #expect(header.sentence == "No priority, 1 Task")
    }

    @Test func anEmptyGroupSaysSo() {
        #expect(TrackerGroupHeaderContent(name: "Overdue", count: 0).sentence == "Overdue, no Tasks")
    }

    @Test func theBuiltInEntriesHaveNamesAndDistinctIcons() {
        let entries = [
            TrackerSidebarContent.today(), .allTasks(), .withoutProject(), .drafts(count: 1), .project(Fixtures.project)
        ]

        #expect(entries.map(\.title) == ["Today", "All Tasks", "No Project", "Drafts", "Organaiser"])
        #expect(Set(entries.map(\.systemImage)).count == entries.count)
    }

    @Test func aSidebarRowReadsItsCount() {
        #expect(TrackerSidebarContent.today(count: 5).sentence == "Today, 5 Tasks")
        #expect(TrackerSidebarContent.allTasks().sentence == "All Tasks")
        #expect(TrackerSidebarContent.drafts(count: 2).sentence == "Drafts, 2")
        #expect(TrackerSidebarContent.drafts(count: 0).sentence == "Drafts")
    }

    @Test func aViewIsNamedLikeItsSidebarRow() {
        let project = Fixtures.project
        let titles = [TrackerViewID.today, .allTasks, .withoutProject, .project(project.id)].map {
            TrackerSidebarContent.view($0, projects: [project]).title
        }
        #expect(titles == ["Today", "All Tasks", "No Project", "Organaiser"])
    }

    @Test func aSavedViewShowsItsNameAndIcon() async throws {
        let clock = FixedWallClock(now: Fixtures.today.start(in: .gmt), timeZone: .gmt)
        let commands = CommandLayer(store: InMemoryTrackerStore(), clock: clock)
        let view = try await commands.execute(CreateSavedView(name: "Hot", icon: .flame), as: .user)
        let content = TrackerSidebarContent.view(.saved(view.id), projects: [], savedViews: [view])
        #expect(content == TrackerSidebarContent(title: "Hot", systemImage: "flame"))
    }

    @Test func everyIconOfASavedViewIsASymbolOfItsOwn() {
        let symbols = SavedViewIcon.allCases.map(\.systemImage)
        #expect(Set(symbols).count == symbols.count)
        #if canImport(AppKit)
        #expect(symbols.filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil } == [])
        #endif
    }

    @Test func onlyTodayShowsACountAndNoneWhenThereIsNothing() {
        #expect(TrackerSidebarContent.view(.today, projects: [], todayCount: 3).count == 3)
        #expect(TrackerSidebarContent.view(.today, projects: [], todayCount: 0).count == nil)
        #expect(TrackerSidebarContent.view(.allTasks, projects: [], todayCount: 3).count == nil)
    }

    @Test func aGroupShowsTheIconOfItsValue() async throws {
        #expect(try await headers(ViewQuery(grouping: .status)) == ["Backlog dashedCircle"])
        #expect(try await headers(ViewQuery(grouping: .priority)) == ["High high", "No priority noPriority"])
        #expect(try await headers(ViewQuery(grouping: .deadline)) == ["Tomorrow calendar", "No Deadline calendar"])
        #expect(try await headers(.today()) == ["Planned for today -"])
        #expect(try await headers(ViewQuery(grouping: .project)) == ["Work folder", "No Project tray"])
    }

    /// Name and icon of each group of two Tasks, one of them with a priority, dates and a Project.
    private func headers(_ query: ViewQuery) async throws -> [String] {
        let clock = FixedWallClock(now: Fixtures.today.start(in: .gmt).addingTimeInterval(36_000), timeZone: .gmt)
        let commands = CommandLayer(store: InMemoryTrackerStore(), clock: clock)
        if query.grouping?.known?.property == .project {
            _ = try await commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        }
        let isInProject = query.grouping?.known?.property == .project
        _ = try await commands.execute(CreateTasks([
            NewTask(title: "Full", fields: TaskFields(
                projectKey: isInProject ? "WORK" : nil, priority: .high, deadline: Fixtures.day(1),
                plannedDate: Fixtures.today)),
            NewTask(title: "Bare")
        ]), as: .user)
        let result = try await commands.execute(ListTasks(query), as: .user)
        let days = RelativeDays(today: result.today, timeZone: .gmt, locale: Locale(identifier: "en_US"))
        return result.groups.map { group in
            let header = TrackerGroupHeaderContent(group, in: result, on: days)
            #expect(header.count == group.count)
            let icon = switch header.icon {
            case .status(let mark): "\(mark.shape)"
            case .priority(let glyph): "\(glyph)"
            case .label(let color): "\(color)"
            case .symbol(let name): name
            case nil: "-"
            }
            return "\(header.name) \(icon)"
        }
    }

    @Test func anEmptyViewSaysWhy() {
        #expect(TrackerEmptyContent(view: .today).title == "Nothing for today")
        #expect(TrackerEmptyContent(view: .allTasks).offersNewTask)
        #expect(!TrackerEmptyContent(view: .allTasks, sprint: .past).offersNewTask)
        #expect(TrackerEmptyContent(view: .today, hasFilter: true).title == "No matching Tasks")
        #expect(TrackerEmptyContent(view: .allTasks, hiddenClosedCount: 1).message
            == "1 Task was closed a while ago and is not shown.")
        #expect(TrackerEmptyContent(view: .allTasks, hiddenClosedCount: 12).message
            == "12 Tasks were closed a while ago and are not shown.")
        #expect(TrackerEmptyContent(view: .allTasks, hasFilter: true, hiddenClosedCount: 12).message
            == "12 Tasks pass the filter. They are closed and not shown.")
        let sprint = TrackerViewID.sprint(2, project: UUID())
        #expect(TrackerEmptyContent(view: sprint, sprint: .upcoming).systemImage == SprintPhase.upcoming.systemImage)
        #expect(TrackerEmptyContent(view: sprint).systemImage == SprintPhase.current.systemImage)
    }
}
