import Foundation
import OrganaiserCore
@testable import OrganaiserDesign
import Testing

/// What rows and cards of a view show of its Tasks, by the display options.
struct TaskItemSourceTests {
    private let commands = CommandLayer(
        store: InMemoryTrackerStore(),
        clock: FixedWallClock(now: Fixtures.today.start(in: Fixtures.timeZone), timeZone: Fixtures.timeZone))

    /// A Task with every property, and one with nothing but a title.
    private func makeTasks() async throws {
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(
            SetProjectSettings(projectKey: "ORG", usesEstimates: true, estimateScale: .fibonacci), as: .user)
        _ = try await commands.execute(CreateLabel(name: "Sync", color: .teal), as: .user)
        _ = try await commands.execute(CreateEpic(name: "Offline", projectKey: "ORG"), as: .user)
        let subtasks = [
            NewTask(title: "One", fields: TaskFields(category: .completed)), NewTask(title: "Two")
        ]
        let full = NewTask(
            title: "Full",
            fields: TaskFields(
                projectKey: "ORG", priority: .high, deadline: Fixtures.day(3), labels: ["Sync"], estimate: 5,
                agent: "Claude", epic: "Offline"),
            subtasks: subtasks)
        let tasks = try await commands.execute(
            CreateTasks([full, NewTask(title: "Bare", fields: TaskFields(projectKey: "ORG"))]), as: .user)
        _ = try await commands.execute(
            AddRelation(
                task: tasks[0].key.description, kind: .blockedBy,
                others: [try #require(tasks.first { $0.title == "Bare" }).key.description]), as: .user)
    }

    private func content(
        of title: String, _ settings: ViewSettings, in view: TrackerViewID = .allTasks
    ) async throws -> TaskItemContent {
        let query = await ViewOptionsModel(commands: commands, settings: settings).query
        let result = try await commands.execute(ListTasks(query), as: .user)
        let projects = try await commands.execute(ListProjects(), as: .user)
        let source = TaskItemSource(
            result, of: view, settings: settings, projects: projects, on: Fixtures.calendarDay)
        return source.content(of: try #require(result.groups.flatMap(\.allTasks).first { $0.title == title }))
    }

    private var everything: ViewSettings {
        var settings = ViewSettings()
        for property in VisibleProperty.allCases { settings.set(property, isShown: true) }
        return settings
    }

    @Test func aTaskShowsEveryPropertyTheUserAsksForInOrder() async throws {
        try await makeTasks()

        let content = try await content(of: "Full", everything)

        #expect(content.values.map(\.kind) == [
            .project, .label, .epic, .created, .agent, .subtasks, .estimate, .blocked, .deadline
        ])
        #expect(content.values.map(\.text) == [
            "Organaiser", "Sync", "Offline", "Today", "Claude", "1/2", "5", "", "Dec 17"
        ])
        #expect(content.priority == .high)
        #expect(content.showsStatusOnCard)
    }

    @Test func theSprintShowsExceptInItsOwnView() async throws {
        try await makeTasks()
        _ = try await commands.execute(
            SetUpSprints(projectKey: "ORG", isOn: true, weeks: 1, startDay: .monday), as: .user)
        _ = try await commands.execute(
            CreateTasks([NewTask(title: "Planned", fields: TaskFields(projectKey: "ORG", sprint: "next"))]), as: .user)
        let project = try #require(try await commands.execute(ListProjects(), as: .user).first)

        let elsewhere = try await content(of: "Planned", ViewSettings())
        let inside = try await content(of: "Planned", ViewSettings(), in: .sprint(1, project: project.id))

        #expect(elsewhere.values.map(\.kind) == [.sprint])
        #expect(inside.values.isEmpty)
    }

    @Test func aSimpleTaskStaysJustATitle() async throws {
        try await makeTasks()

        let content = try await content(of: "Bare", ViewSettings())

        #expect(content.values.isEmpty)
        #expect(content.priority == nil)
    }

    @Test func whatTheUserHidesDoesNotShow() async throws {
        try await makeTasks()
        var settings = everything
        for property in [.taskKey] + [TaskProperty.status, .priority, .label, .epic].compactMap(VisibleProperty.init) {
            settings.set(property, isShown: false)
        }

        let content = try await content(of: "Full", settings)

        #expect(!content.showsKey)
        #expect(content.status == nil)
        #expect(content.priority == nil)
        #expect(!content.values.map(\.kind).contains { $0 == .label || $0 == .epic })
    }

    @Test func whatTheHeadersSayIsNotRepeated() async throws {
        try await makeTasks()
        var settings = everything
        settings.query.grouping = TaskGrouping(.epic).map { Choice($0) }
        settings.query.subgrouping = TaskGrouping(.agent).map { Choice($0) }

        let kinds = try await content(of: "Full", settings).values.map(\.kind)

        #expect(!kinds.contains { $0 == .epic || $0 == .agent })
        #expect(kinds.contains(.label))
    }

    @Test func aCardLeavesOutThePriorityItsSwimlaneSays() async throws {
        try await makeTasks()
        var settings = everything
        settings.query.grouping = TaskGrouping(.status).map { Choice($0) }
        #expect(try await content(of: "Full", settings).showsPriorityOnCard)

        settings.query.subgrouping = TaskGrouping(.priority).map { Choice($0) }
        let content = try await content(of: "Full", settings)

        #expect(!content.showsPriorityOnCard)
        #expect(!content.showsStatusOnCard)
        #expect(content.priority == .high)  // A row keeps it: its icons stand in columns.
    }
}
