import Foundation
@testable import OrganaiserCore
import Testing

/// Labels, the Agent and the epic of the highlighted Task or the selected ones: what not every Project uses.
@MainActor
struct TaskActionsMenuTests {
    private let screen = TaskActionsTestbed()
    private var actions: TaskActionsModel { screen.actions }

    private func tasks(_ titles: String...) async throws {
        for title in titles { try await screen.bed.task(title) }
        await screen.open(.allTasks)
    }

    private func current() -> [String] {
        actions.menu?.content.entries.filter(\.isCurrent).map(\.name) ?? []
    }

    @Test func labelsAreSetForSeveralTasksInOneMenuThatStaysOpen() async throws {
        for name in ["Bug", "Idea"] { try await screen.bed.commands.label(name) }
        try await tasks("One", "Two")
        _ = try await screen.bed.commands.execute(
            UpdateTasks([TaskUpdate(task: "T-1", fields: TaskFields(labels: ["Bug"]))]), as: .user)
        await screen.tracker.refresh()
        try screen.select("One", "Two")
        await screen.press(.us("l"))
        #expect(current().isEmpty)
        try await screen.choose("Bug")
        try await screen.choose("Idea")
        #expect(actions.menu != nil)
        #expect(screen.tracker.groups.flatMap(\.tasks).allSatisfy { $0.labelIDs?.count == 2 })
        actions.closeMenu()
        await screen.press(.us("l"))
        #expect(current() == ["Bug", "Idea"])
    }

    @Test func theEpicMenuAlsoSetsAMilestoneAndTakesItAway() async throws {
        let work = try await screen.bed.project("Work", "WORK")
        try await screen.bed.commands.epic("Launch", in: "WORK", milestones: ["Beta"])
        try await screen.bed.task("First", in: "WORK")
        await screen.open(.project(work.id))
        await screen.press(.us(.downArrow), .us("p", [.shift]))
        #expect(actions.menu?.content.entries.map(\.name) == ["No epic", "Launch", "Beta"])
        try await screen.choose("Beta")
        #expect(try await screen.bed.commands.place(of: "WORK-1") == "Launch / Beta")
        await screen.press(.us("p", [.shift]))
        #expect(actions.menu?.content.entries.filter(\.isCurrent).map(\.name) == ["Beta"])
        try await screen.choose("Launch")
        #expect(try await screen.bed.commands.place(of: "WORK-1") == "Launch / -")
    }

    @Test func tasksOfOneProjectGetItsEpicAndLeaveIt() async throws {
        _ = try await screen.bed.project("Work", "WORK")
        try await screen.bed.commands.epic("Launch", in: "WORK")
        try await screen.bed.commands.epic("Old", in: "WORK", state: .completed)
        try await screen.bed.task("One", in: "WORK")
        try await screen.bed.task("Two", in: "WORK")
        try await screen.bed.task("Other")
        await screen.open(.allTasks)
        try screen.select("One", "Two")
        await screen.press(.us("p", [.shift]))
        #expect(actions.menu?.content.entries.map(\.name) == ["No epic", "Launch"])
        try await screen.choose("Launch")
        #expect(try await screen.bed.commands.place(of: "WORK-2") == "Launch / -")
        await screen.press(.us("p", [.shift]))
        #expect(current() == ["Launch"])
        try await screen.choose("No epic")
        #expect(try await screen.bed.commands.place(of: "WORK-1") == "- / -")

        try screen.select("Other")
        await screen.press(.us("p", [.shift]))
        #expect(actions.menu == nil)
        #expect(actions.notice != nil)
    }

    @Test func whatNothingCanBeSetToOpensNoMenuAndSaysWhy() async throws {
        try await tasks("One")
        #expect(!actions.properties(for: try screen.row("One").task).contains(.epic))
        await screen.press(.us(.downArrow), .us("p", [.shift]))
        #expect(actions.menu == nil)
        #expect(actions.notice != nil)
    }

    @Test func aNewLabelIsMadeForTheSelectedTasksInTheirMenu() async throws {
        _ = try await screen.bed.project("Work", "WORK")
        try await screen.bed.task("One", in: "WORK")
        try await screen.bed.task("Two", in: "WORK")
        await screen.open(.allTasks)
        try screen.select("One", "Two")
        await screen.press(.us("l"))
        actions.menu?.content.text = "Bug"
        try await screen.choose("Create “Bug”")
        #expect(current() == ["Bug"])
        for key in ["WORK-1", "WORK-2"] { #expect(try await screen.bed.commands.labels(of: key) == ["Bug"]) }
        #expect(try await screen.bed.commands.execute(ListLabels(), as: .user).first?.projectID != nil)
    }

    @Test func anAgentIsSetByTypingItsName() async throws {
        try await tasks("One")
        await screen.press(.us(.downArrow), .us("a"))
        actions.menu?.content.text = "Codex"
        try await screen.choose("Codex")
        #expect(try await screen.bed.commands.execute(GetTask(task: "T-1"), as: .user).task.agent == "Codex")
    }
}
