import Foundation
@testable import OrganaiserCore
import Testing

/// `⇧C`: the sprint of the highlighted Task, of the selected ones, on the Task page and in the new-Task dialog.
@MainActor
struct SprintPropertyTests {
    private let screen = TaskActionsTestbed()
    private var actions: TaskActionsModel { screen.actions }
    private var commands: CommandLayer { screen.bed.commands }

    /// WORK plans in sprints of a week from Monday 14 December, which is today; HOME does not.
    private func setUp() async throws {
        for key in ["WORK", "HOME"] {
            _ = try await screen.bed.project("Project \(key)", key)
            try await screen.bed.task("\(key) one", in: key)
            try await screen.bed.task("\(key) two", in: key)
        }
        try await commands.weeklySprints(in: "WORK")
        await screen.open(.allTasks)
    }

    private func sprint(_ task: String) async throws -> String? {
        try await commands.execute(GetTask(task: task), as: .user).sprint?.name
    }

    private var entries: [String] { actions.menu?.content.entries.map(\.name) ?? [] }
    private var current: [String] { actions.menu?.content.entries.filter(\.isCurrent).map(\.name) ?? [] }

    // MARK: On the list

    @Test func severalTasksGetASprintAndLeaveIt() async throws {
        try await setUp()
        try screen.select("WORK one", "WORK two")
        await screen.press(.us("c", [.shift]))
        #expect(actions.menu?.content.prompt == "Set Sprint of 2 Tasks…")
        #expect(entries == ["No sprint", "Sprint 1", "Sprint 2", "Sprint 3"])
        #expect(actions.menu?.content.entries.map(\.detail) == [
            nil, "until Dec 20", "Dec 21 – 27", "Dec 28 – Jan 3"
        ])
        #expect(current == ["No sprint"])
        try await screen.choose("Sprint 2")
        #expect(try await sprint("WORK-1") == "Sprint 2")
        #expect(try await sprint("WORK-2") == "Sprint 2")
        await screen.press(.us("c", [.shift]))
        #expect(current == ["Sprint 2"])
        try await screen.choose("No sprint")
        #expect(try await sprint("WORK-1") == nil)
        #expect(try await screen.log().prefix(2) == ["update_tasks", "update_tasks"])
    }

    @Test func theMenuFindsASprintByItsPlaceAndItsNumber() async throws {
        try await setUp()
        try screen.select("WORK one")
        await screen.press(.us("c", [.shift]))
        let menu = try #require(actions.menu?.content)
        for (text, name) in [("curr", "Sprint 1"), ("next", "Sprint 2"), ("3", "Sprint 3"), ("no", "No sprint")] {
            menu.text = text
            let choice = await menu.chooseHighlighted()
            #expect(menu.entries.first { $0.choice == choice }?.name == name, "\(text)")
        }
    }

    @Test func aProjectWithoutSprintsShowsNoTraceOfThem() async throws {
        try await setUp()
        #expect(actions.properties(for: try screen.row("WORK one").task).contains(.sprint))
        #expect(!actions.properties(for: try screen.row("HOME one").task).contains(.sprint))
        try screen.select("HOME one")
        await screen.press(.us("c", [.shift]))
        #expect(actions.menu == nil)
        #expect(actions.notice == "The Task is not in a Project with sprints.")
        actions.notice = nil
        try screen.select("WORK one")
        await screen.press(.us("c", [.shift]))
        #expect(actions.menu == nil)
        #expect(actions.notice == "Only Tasks of the same Project can be in a sprint.")
    }

    @Test func aSprintThatIsOverIsOfferedOnlyWhereATaskIsInIt() async throws {
        try await setUp()
        _ = try await commands.execute(UpdateTasks([TaskUpdate(
            task: "WORK-1", fields: TaskFields(category: .completed, sprint: "current"))]), as: .user)
        screen.bed.clock.advance(by: 7 * 86400)
        await screen.open(.allTasks)
        try screen.select("WORK one")
        await screen.press(.us("c", [.shift]))
        #expect(entries == ["No sprint", "Sprint 1", "Sprint 2", "Sprint 3", "Sprint 4"])
        #expect(current == ["Sprint 1"])
        actions.closeMenu()
        await screen.press(.us(.escape))
        try screen.select("WORK two")
        await screen.press(.us("c", [.shift]))
        #expect(entries == ["No sprint", "Sprint 2", "Sprint 3", "Sprint 4"])
    }

    @Test func thePaletteSetsTheSprint() async throws {
        try await setUp()
        try screen.select("WORK one")
        actions.perform(.commandPalette)
        actions.palette.text = "sprint"
        await actions.palette.chooseHighlighted()
        #expect(actions.palette.isChoosingValue)
        actions.palette.text = "current"
        await actions.palette.chooseHighlighted()
        await actions.settle()
        #expect(try await sprint("WORK-1") == "Sprint 1")
    }

    @Test func thePaletteOpensASprint() async throws {
        try await setUp()
        actions.perform(.commandPalette)
        actions.palette.text = "sprint 2"
        await actions.palette.settle()
        let entries = actions.palette.sections.flatMap(\.entries)
        #expect(entries.first { $0.title == "Sprint 2" }?.sprintPhase == .upcoming)
        await actions.palette.chooseHighlighted()
        let work = try #require(screen.tracker.projects.first { $0.key == "WORK" })
        #expect(screen.tracker.view == .sprint(2, project: work.id))
    }

    // MARK: On the Task page

    @Test func thePageListsTheSprintOnlyWhereTheProjectUsesThem() async throws {
        let page = try await TaskPageTestbed(projectKey: "ORG")
        #expect(!page.model.addableProperties.contains(.sprint))
        try await page.commands.weeklySprints(in: "ORG", from: .friday)
        await page.model.refresh()
        #expect(page.model.addableProperties.contains(.sprint))
        page.model.openMenu = .property(.sprint)
        let menu = try #require(page.model.menuContent)
        menu.text = "next"
        await page.model.choose(try #require(await menu.chooseHighlighted()))
        #expect(page.model.setProperties.contains(.sprint))
        #expect(page.model.values?.sprint?.name == "Sprint 2")

        _ = try await page.commands.execute(SetUpSprints(projectKey: "ORG", isOn: false), as: .user)
        await page.model.refresh()
        #expect(!page.model.setProperties.contains(.sprint) && !page.model.addableProperties.contains(.sprint))
    }

    // MARK: In the dialog

    @Test func theDialogOffersTheSprintsOfItsProject() async throws {
        let dialog = NewTaskTestbed()
        _ = try await dialog.project("Home", "HOME")
        _ = try await dialog.project("Work", "WORK")
        try await dialog.commands.weeklySprints(in: "WORK", from: .friday)
        let model = await dialog.open(.new(TaskFields(projectKey: "WORK")))
        #expect(model.press(.us("c", [.shift, .control]), isEditingText: true))
        #expect(model.openMenu == .sprint)
        try await model.set(.sprint, typing: "next")
        #expect(model.values?.sprint?.name == "Sprint 2")
        model.title = "Write"
        model.createsMore = true
        await model.create()
        #expect(try await dialog.details("WORK-1").sprint?.name == "Sprint 2")

        try await model.set(.sprint, typing: "current")
        try await model.set(.sprint, typing: "no sprint")
        #expect(model.values?.sprint == nil)
        try await model.set(.sprint, typing: "current")
        try await model.set(.project, typing: "home")
        #expect(model.leftOut == ["Sprint"])
        #expect(!model.properties.contains(.sprint))
        #expect(!model.press(.us("c", [.shift]), isEditingText: false))
    }

    @Test func theDialogNamesTheSprintAViewMeansByCurrent() async throws {
        let dialog = NewTaskTestbed()
        _ = try await dialog.project("Work", "WORK")
        try await dialog.commands.weeklySprints(in: "WORK", from: .friday)
        let model = await dialog.open(.new(TaskFields(projectKey: "WORK", sprint: "current")))
        #expect(model.values?.sprint?.name == "Sprint 1")
    }

    @Test func aNewSubtaskShowsTheSprintItTakesOnceItIsInAnActiveStatus() async throws {
        let dialog = NewTaskTestbed()
        _ = try await dialog.project("Work", "WORK")
        try await dialog.commands.weeklySprints(in: "WORK", from: .friday)
        _ = try await dialog.commands.execute(CreateTasks([NewTask(title: "Trip", fields: TaskFields(
            projectKey: "WORK", sprint: "current"))]), as: .user)
        let model = await dialog.open(.new(TaskFields(parent: "WORK-1")))
        #expect(model.values?.sprint == nil)
        try await model.set(.status, typing: "to do")
        #expect(model.values?.sprint?.name == "Sprint 1")
        try await model.set(.status, typing: "backlog")
        #expect(model.values?.sprint == nil)
        try await model.set(.status, typing: "to do")
        model.title = "Pack"
        await model.create()
        #expect(try await dialog.details("WORK-2").sprint?.name == "Sprint 1")
    }
}

extension CommandLayer {
    /// Switches on sprints of one week in the Project; 14 December 2026 is a Monday, 15 January 2027 a Friday.
    func weeklySprints(in projectKey: String, from startDay: Weekday = .monday) async throws {
        _ = try await execute(
            SetUpSprints(projectKey: projectKey, isOn: true, weeks: 1, startDay: startDay), as: .user)
    }
}
