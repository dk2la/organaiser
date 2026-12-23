import Foundation
@testable import OrganaiserCore
import Testing

/// Setting the Status rules, by command and on the settings screen of a Project.
@MainActor
struct StatusRuleSettingsTests {
    private func model(_ bed: GitHubBed) async throws -> StatusRulesModel {
        let projects = try await bed.commands.execute(ListProjects(), as: .user)
        let model = StatusRulesModel(
            commands: bed.commands, project: try #require(projects.first { $0.key == "WORK" }).id)
        await model.refresh()
        return model
    }

    private func names(_ rules: BranchStatusRules) -> [String?] { rules.outcomes.map(\.status?.name) }

    @Test func aNewProjectHasTheDefaults() async throws {
        let model = try await model(try await GitHubBed())
        #expect(model.branches.map(\.branch) == [nil])
        #expect(names(model.branches[0]) == [nil, "In Progress", nil, nil, "Done"])
        #expect(model.statuses.map(\.name) == ["Backlog", "To Do", "In Progress", "Done", "Canceled"])
    }

    @Test func rulesForABranchAreAddedChangedAndRemoved() async throws {
        let bed = try await GitHubBed()
        let model = try await model(bed)
        let toDo = try #require(model.statuses.first { $0.name == "To Do" })
        await model.choose(.status(toDo.id), for: .opened, on: model.branches[0])
        #expect(names(model.branches[0])[1] == "To Do")

        model.newBranch = " release/* "
        await model.addBranch()
        #expect(model.newBranch.isEmpty)
        #expect(model.branches.map(\.branch) == [nil, "release/*"])
        #expect(model.choice(for: .merged, on: model.branches[1]) == .asForEveryBranch)
        await model.choose(.noAction, for: .merged, on: model.branches[1])
        #expect(model.choice(for: .merged, on: model.branches[1]) == .noAction)
        #expect(model.choice(for: .opened, on: model.branches[1]) == .asForEveryBranch)
        #expect(names(model.branches[1])[1] == "To Do")
        #expect(try await bed.log().first?.summary == "Set the Status rule for pull requests merged into “release/*”")

        // Without its last rule it stays on the screen until the user removes it.
        await model.choose(.asForEveryBranch, for: .merged, on: model.branches[1])
        #expect(model.branches.map(\.branch) == [nil, "release/*"])
        await model.choose(.noAction, for: .drafted, on: model.branches[1])
        await model.remove(model.branches[1])
        #expect(model.branches.map(\.branch) == [nil])
        _ = try await bed.commands.execute(UndoLastChange(), as: .user)
        await model.refresh()
        #expect(model.branches.map(\.branch) == [nil, "release/*"])
    }

    @Test func whatIsNoBranchOrNoStatusOfTheProjectIsRefused() async throws {
        let bed = try await GitHubBed()
        let model = try await model(bed)
        for text in ["", "a b"] {
            model.newBranch = text
            await model.addBranch()
            #expect(model.errorMessage?.contains("branch") == true)
        }
        #expect(model.branches.count == 1)
        await #expect(throws: CommandError.self) { try await bed.setRule(.opened, to: "Nowhere") }
        // A Task gets into Duplicate by a Relation only, as with every other command.
        let error = await #expect(throws: CommandError.self) { try await bed.setRule(.opened, to: " duplicate ") }
        #expect(error?.localizedDescription.contains("Only a duplicate is in the Status “Duplicate”") == true)
    }

    @Test(arguments: [
        ("main", "main", true), ("main", "Main", false), ("main", "main2", false), ("release/*", "release/1/a", true),
        ("release/*", "release", false), ("*", "", true), ("*-fix", "a-fix", true), ("*-fix", "a-fix-b", false),
        ("a*b*c", "aXbYbc", true), ("a*b*c", "acb", false), ("ab*ba", "aba", false), ("a.c", "abc", false)
    ])
    func aStarStandsForAnyCharacters(pattern: String, branch: String, fits: Bool) {
        #expect(BranchPattern(text: pattern).matches(branch) == fits)
    }

    @Test func aProjectDeletedForGoodTakesItsRulesAlong() async throws {
        let bed = try await GitHubBed()
        try await bed.setRule(.opened, to: nil)
        _ = try await bed.commands.execute(DeleteProject(projectKey: "WORK"), as: .user)
        _ = try await bed.commands.execute(EmptyTrash(), as: .user)
        #expect(try await bed.store.load().filter { $0.id.kind == .statusRule }.isEmpty)
    }

    // MARK: Copying a branch name

    @Test func copyingABranchNameStartsTheTaskWhereTheProjectAsksForThat() async throws {
        let bed = TaskActionsTestbed()
        bed.actions.copy = { _ in }
        let commands = bed.bed.commands
        let project = try await commands.execute(
            CreateProject(name: "Org", key: "ORG", starterTasks: ["One"]), as: .user)
        let status = { try await commands.execute(GetTask(task: "ORG-1"), as: .user).status.name }
        await bed.open(.project(project.id))
        let copy = {
            bed.actions.perform(.copyBranchName, on: try bed.row("One"))
            await bed.actions.settle()
        }
        try await copy()
        #expect(try await status() == "Backlog")

        _ = try await commands.execute(SetProjectSettings(projectKey: "ORG", startsWithBranchName: true), as: .user)
        try await copy()
        #expect(try await status() == "In Progress")
        #expect(try await commands.execute(ListActivityLog(), as: .user).first?.actor == .user)

        // One that went on already is left alone.
        _ = try await commands.execute(
            UpdateTasks([TaskUpdate(task: "ORG-1", fields: TaskFields(status: "Done"))]), as: .user)
        await bed.actions.tracker.refresh()
        _ = try await commands.execute(StartTasksByBranchName(tasks: [
            try await commands.execute(GetTask(task: "ORG-1"), as: .user).task.id
        ]), as: .user)
        #expect(try await status() == "Done")
    }
}
