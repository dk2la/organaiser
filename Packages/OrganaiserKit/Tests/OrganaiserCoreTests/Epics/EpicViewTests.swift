import Foundation
@testable import OrganaiserCore
import Testing

/// The epics in the Tracker's sidebar, and the Tasks of an epic as a view.
@MainActor
struct EpicViewTests {
    private let screen = TaskActionsTestbed()
    private var tracker: TrackerModel { screen.tracker }

    private func setUp() async throws -> Epic {
        _ = try await screen.bed.project("Work", "WORK")
        _ = try await screen.bed.project("Home", "HOME")
        let epic = try await screen.bed.commands.epic("Launch", in: "WORK", milestones: ["Beta"])
        try await screen.bed.task("One", in: "WORK")
        try await screen.bed.task("Two", in: "WORK")
        _ = try await screen.bed.commands.execute(
            UpdateTasks([TaskUpdate(task: "WORK-1", fields: TaskFields(epic: "Launch"))]), as: .user)
        return epic
    }

    @Test func theSidebarKnowsWhichProjectsHaveEpics() async throws {
        let epic = try await setUp()
        await tracker.refresh()
        #expect(tracker.epics.map(\.id) == [epic.id])
        #expect(tracker.projects.first { $0.id == tracker.epics[0].projectID }?.key == "WORK")
    }

    @Test func theTasksOfAnEpicOpenAsAViewAndNewOnesJoinIt() async throws {
        let epic = try await setUp()
        await screen.open(.epic(epic.id, project: epic.projectID))
        #expect(tracker.groups.flatMap(\.tasks).map(\.title) == ["One"])
        #expect(tracker.groups.first?.property == .status)
        let fields = tracker.newTaskFields()
        #expect(fields.epic == epic.id.uuidString && fields.projectKey == "WORK")

        tracker.options.select(grouping: try #require(tracker.options.groupings.first { $0.name == "Milestone" }))
        tracker.options.setShowsEmptyGroups(true)
        await tracker.refresh()
        let beta = try #require(tracker.groups.first { $0.name == "Beta" })
        _ = try await screen.bed.commands.execute(
            CreateTasks([NewTask(title: "Three", fields: tracker.newTaskFields(in: beta))]), as: .user)
        #expect(try await screen.bed.commands.place(of: "WORK-3") == "Launch / Beta")
    }

    @Test func deletingTheOpenEpicGoesOnToItsProject() async throws {
        let epic = try await setUp()
        await screen.open(.epic(epic.id, project: epic.projectID))
        _ = try await screen.bed.commands.execute(DeleteEpic(epic: "Launch"), as: .agent(name: "Claude"))
        await tracker.refresh()
        #expect(tracker.view == .project(epic.projectID))
        #expect(tracker.epics.isEmpty)
    }

    @Test func theSidebarMarksTheEpicsWhileOneIsOpenAlsoBelowATask() async throws {
        let epic = try await setUp()
        await screen.open(.project(epic.projectID))
        #expect(tracker.hasEpics(epic.projectID))
        #expect(tracker.projectOfShownEpics(on: []) == nil)
        #expect(tracker.projectOfShownEpics(on: [.epics(epic.projectID)]) == epic.projectID)
        #expect(tracker.projectOfShownEpics(on: [.epic(epic.id), .task(UUID())]) == epic.projectID)
        #expect(tracker.projectOfShownEpics(on: [.epic(epic.id), .projectSettings(epic.projectID)]) == nil)
        await screen.open(.epic(epic.id, project: epic.projectID))
        #expect(tracker.projectOfShownEpics(on: []) == epic.projectID)
    }

    @Test func aNewTaskFromThePageOfAnEpicIsInIt() async throws {
        let epic = try await setUp()
        await screen.open(.allTasks)
        screen.tracker.navigator.open(.epic(epic.id))
        screen.actions.startNewTask()
        let dialog = try #require(screen.actions.newTask)
        await dialog.fit()
        #expect(dialog.values?.epic?.id == epic.id)
        #expect(dialog.values?.project?.key == "WORK")
    }

    @Test func theColumnBelowThePageOfAnEpicDoesNotFillInANewTask() async throws {
        let epic = try await setUp()
        await screen.open(.project(epic.projectID))
        let column = try #require(tracker.groups.first)
        screen.navigator.open(.epic(epic.id))
        screen.actions.startNewTask(in: column)
        let dialog = try #require(screen.actions.newTask)
        await dialog.fit()
        #expect(dialog.values?.epic?.id == epic.id)
    }

    @Test func thePaletteOpensThePageOfAnEpicThatIsNotOver() async throws {
        let epic = try await setUp()
        try await screen.bed.commands.epic("Launch pad", in: "WORK", state: .canceled)
        await screen.open(.allTasks)
        await screen.openPalette()
        await screen.type("laun")
        #expect(screen.entries == ["Launch"])
        await screen.actions.palette.chooseHighlighted()
        #expect(screen.navigator.path.last == .epic(epic.id))
    }
}
