import Foundation
@testable import OrganaiserCore
import Testing

/// `⇧E`: the estimate of the highlighted Task, of the selected ones, on the Task page and in the new-Task dialog.
@MainActor
struct EstimatePropertyTests {
    private let screen = TaskActionsTestbed()
    private var actions: TaskActionsModel { screen.actions }
    private var commands: CommandLayer { screen.bed.commands }

    private func setUp(_ scales: [String: EstimateScale?]) async throws {
        for (key, scale) in scales.sorted(by: { $0.key < $1.key }) {
            _ = try await screen.bed.project("Project \(key)", key)
            if let scale {
                _ = try await commands.execute(
                    SetProjectSettings(projectKey: key, usesEstimates: true, estimateScale: scale), as: .user)
            }
            try await screen.bed.task("\(key) one", in: key)
            try await screen.bed.task("\(key) two", in: key)
        }
        await screen.open(.allTasks)
    }

    private func estimate(_ task: String) async throws -> String? {
        try await commands.execute(GetTask(task: task), as: .user).estimate?.name
    }

    private var entries: [String] { actions.menu?.content.entries.map(\.name) ?? [] }
    private var current: [String] { actions.menu?.content.entries.filter(\.isCurrent).map(\.name) ?? [] }

    // MARK: On the list

    @Test func severalTasksGetAnEstimateAndLoseIt() async throws {
        try await setUp(["AAA": .fibonacci])
        try screen.select("AAA one", "AAA two")
        await screen.press(.us("e", [.shift]))
        #expect(entries == ["No estimate", "1 point", "2 points", "3 points", "5 points", "8 points"])
        #expect(current == ["No estimate"])
        try await screen.choose("5 points")
        #expect(try await estimate("AAA-1") == "5")
        #expect(try await estimate("AAA-2") == "5")
        await screen.press(.us("e", [.shift]))
        #expect(current == ["5 points"])
        try await screen.choose("No estimate")
        #expect(try await estimate("AAA-1") == nil)
    }

    @Test func tasksOfSeveralProjectsAreOfferedWhatAllOfThemHave() async throws {
        try await setUp(["AAA": .fibonacci, "BBB": .tShirt, "CCC": .exponential])
        try screen.select("AAA one", "CCC one")
        await screen.press(.us("e", [.shift]))
        #expect(entries == ["No estimate", "1 point", "2 points", "8 points"])
        actions.closeMenu()
        try screen.select("BBB one")
        await screen.press(.us("e", [.shift]))
        #expect(entries == ["No estimate", "1 point", "2 points", "8 points"])
    }

    @Test func aProjectWithoutEstimatesShowsNoTraceOfThem() async throws {
        try await setUp(["AAA": .fibonacci, "BBB": nil])
        #expect(actions.properties(for: try screen.row("AAA one").task).contains(.estimate))
        #expect(!actions.properties(for: try screen.row("BBB one").task).contains(.estimate))
        try screen.select("BBB one")
        await screen.press(.us("e", [.shift]))
        #expect(actions.menu == nil)
        #expect(actions.notice != nil)
    }

    @Test func aValueTheScaleNoLongerOffersStaysMarked() async throws {
        try await setUp(["AAA": .fibonacci])
        _ = try await commands.execute(
            UpdateTasks([TaskUpdate(task: "AAA-1", fields: TaskFields(estimate: 3))]), as: .user)
        _ = try await commands.execute(SetProjectSettings(projectKey: "AAA", estimateScale: .exponential), as: .user)
        await screen.tracker.refresh()
        try screen.select("AAA one")
        await screen.press(.us("e", [.shift]))
        #expect(entries == ["No estimate", "1 point", "2 points", "3 points", "4 points", "8 points", "16 points"])
        #expect(current == ["3 points"])
    }

    // MARK: On the Task page

    @Test func thePageListsTheEstimateOnlyWhereTheProjectUsesThem() async throws {
        let page = try await TaskPageTestbed(projectKey: "ORG")
        #expect(!page.model.addableProperties.contains(.estimate))
        _ = try await page.commands.execute(
            SetProjectSettings(projectKey: "ORG", usesEstimates: true, estimateScale: .tShirt), as: .user)
        await page.model.refresh()
        #expect(page.model.addableProperties.contains(.estimate))
        page.model.openMenu = .property(.estimate)
        let menu = try #require(page.model.menuContent)
        menu.text = "m"
        await page.model.choose(try #require(await menu.chooseHighlighted()))
        #expect(try await page.stored().estimate == 3)
        #expect(page.model.setProperties.contains(.estimate))
        #expect(page.model.values?.estimate?.inWords == "M")

        _ = try await page.commands.execute(SetProjectSettings(projectKey: "ORG", usesEstimates: false), as: .user)
        await page.model.refresh()
        #expect(!page.model.setProperties.contains(.estimate) && !page.model.addableProperties.contains(.estimate))
        // Switched on again, the value is back.
        _ = try await page.commands.execute(SetProjectSettings(projectKey: "ORG", usesEstimates: true), as: .user)
        await page.model.refresh()
        #expect(page.model.values?.estimate?.inWords == "M")
    }

    // MARK: In the dialog

    @Test func theDialogOffersTheScaleOfItsProjectAndDropsWhatAnotherDoesNotHave() async throws {
        let dialog = NewTaskTestbed()
        _ = try await dialog.project("Home", "HOME")
        _ = try await dialog.project("Work", "WORK")
        _ = try await dialog.project("Run", "RUN")
        for (key, scale) in [("WORK", EstimateScale.fibonacci), ("RUN", .linear)] {
            _ = try await dialog.commands.execute(
                SetProjectSettings(projectKey: key, usesEstimates: true, estimateScale: scale), as: .user)
        }
        let model = await dialog.open(.new(TaskFields(projectKey: "WORK")))
        #expect(model.press(.us("e", [.shift]), isEditingText: false))
        #expect(model.openMenu == .estimate)
        try await model.set(.estimate, typing: "5")
        try await model.set(.project, typing: "run")
        #expect(model.values?.estimate?.points == 5)
        try await model.set(.project, typing: "work")
        try await model.set(.estimate, typing: "8")
        try await model.set(.project, typing: "run")
        #expect(model.values?.estimate == nil)
        #expect(model.leftOut == ["Estimate"])
        try await model.set(.estimate, typing: "3")
        model.title = "Train"
        model.createsMore = true
        await model.create()
        #expect(try await dialog.details("RUN-1").estimate?.name == "3")

        try await model.set(.project, typing: "home")
        #expect(!model.properties.contains(.estimate))
        #expect(!model.press(.us("e", [.shift]), isEditingText: false))
    }
}
