import Foundation
@testable import OrganaiserCore
import Testing

/// The sprints below a Project in the sidebar, and the view of one.
@MainActor
struct SprintSidebarTests {
    private let bed = ViewTestbed()
    private let tracker: TrackerModel

    init() {
        tracker = TrackerModel(commands: bed.commands)
    }

    /// WORK plans in sprints of a week from today, Monday 14 December.
    private func setUp() async throws -> Project {
        let work = try await bed.project("Work", "WORK")
        try await bed.commands.weeklySprints(in: "WORK")
        for (title, sprint) in [("Now", "current"), ("Later", "next"), ("Some day", nil)] {
            _ = try await bed.commands.execute(CreateTasks([NewTask(title: title, fields: TaskFields(
                projectKey: "WORK", category: .unstarted, sprint: sprint))]), as: .user)
        }
        return work
    }

    private func names(_ project: Project) -> [String] { tracker.sprints(of: project.id).map(\.name) }

    @Test func onlyAProjectThatUsesSprintsShowsTheCurrentAndTheUpcomingOnes() async throws {
        let home = try await bed.project("Home", "HOME")
        await tracker.refresh()
        #expect(tracker.sprints.isEmpty)
        let work = try await setUp()
        await tracker.refresh()
        #expect(names(work) == ["Sprint 1", "Sprint 2", "Sprint 3"])
        #expect(!tracker.usesSprints(home.id))

        bed.clock.advance(by: 7 * 86400)
        await tracker.refresh()
        #expect(names(work) == ["Sprint 2", "Sprint 3", "Sprint 4"])
        #expect(tracker.sprints(of: work.id).map(\.phase) == [.current, .upcoming, .upcoming])
    }

    @Test func aSprintOpensItsTasksGroupedByTheStatusesOfItsProject() async throws {
        let work = try await setUp()
        tracker.open(.sprint(1, project: work.id))
        await tracker.refresh()
        #expect(tracker.outline == ["To Do: Now"])
        #expect(tracker.openSprint?.dates(in: Locale(identifier: "en_US")) == "Dec 14 – 20")
        tracker.open(.sprint(2, project: work.id))
        await tracker.refresh()
        #expect(tracker.outline == ["To Do: Later"])
    }

    @Test func aNewTaskGoesIntoTheOpenSprint() async throws {
        let work = try await setUp()
        tracker.open(.sprint(2, project: work.id))
        await tracker.refresh()
        let group = try #require(tracker.groups.first)
        #expect(tracker.canCreateTask(in: group))
        let fields = tracker.newTaskFields(in: group)
        #expect(fields.projectKey == "WORK")
        let task = try await bed.commands.execute(CreateTasks([NewTask(title: "New", fields: fields)]), as: .user)[0]
        #expect(try await bed.commands.execute(GetTask(task: task.key.description), as: .user).sprint?.number == 2)
        #expect(tracker.newTaskFields().sprint == fields.sprint)
    }

    @Test func aSprintThatEndsWhileItIsOpenShowsWhatWasDoneInItAndTakesNothingNew() async throws {
        let work = try await setUp()
        try await bed.commands.execute(MoveTask(task: "WORK-1", category: .completed), as: .user)
        _ = try await bed.commands.execute(CreateTasks([NewTask(title: "Open", fields: TaskFields(
            projectKey: "WORK", category: .unstarted, sprint: "current"))]), as: .user)
        tracker.open(.sprint(1, project: work.id))
        bed.clock.advance(by: 21 * 86400)
        await tracker.refresh()
        #expect(tracker.view == .sprint(1, project: work.id))
        #expect(tracker.outline == ["Done: Now"])
        #expect(tracker.openSprint == nil)
        #expect(tracker.newTaskFields().sprint == nil)
        #expect(!tracker.groups.contains(where: tracker.canCreateTask))
    }

    @Test func theViewGoesOnToTheProjectWhenItNoLongerUsesSprints() async throws {
        let work = try await setUp()
        tracker.open(.sprint(1, project: work.id))
        await tracker.refresh()
        tracker.navigator.open(.projectSettings(work.id))
        _ = try await bed.commands.execute(SetUpSprints(projectKey: "WORK", isOn: false), as: .user)
        await tracker.refresh()
        #expect(tracker.navigator.path == [.projectSettings(work.id)])
        #expect(tracker.view == .project(work.id))
        #expect(tracker.outline == ["To Do: Now, Later, Some day"])
        #expect(tracker.sprints.isEmpty)
    }

    @Test func theViewGoesOnToTodayWhenTheProjectIsGone() async throws {
        let work = try await setUp()
        tracker.open(.sprint(1, project: work.id))
        await tracker.refresh()
        _ = try await bed.commands.execute(DeleteProject(projectKey: "WORK"), as: .user)
        await tracker.refresh()
        #expect(tracker.view == .today)
        #expect(tracker.errorMessage == nil)
    }
}
