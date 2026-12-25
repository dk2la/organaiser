import Foundation
import OrganaiserCore
import Testing

/// The Agent a Task is for: a name, with the Agents that have connected as suggestions.
struct TaskAgentTests {
    private let bed = ViewTestbed()

    private func agent(of task: String) async throws -> String? {
        try await bed.commands.execute(GetTask(task: task), as: .user).task.agent
    }

    private func suggestions() async throws -> [String] {
        let list = try await bed.commands.execute(ListTaskProperties(), as: .user)
        return try #require(list[.agent]).options.map(\.name)
    }

    private func set(_ agent: String?, on task: String) async throws {
        _ = try await bed.commands.execute(UpdateTasks([
            TaskUpdate(task: task, fields: TaskFields(agent: agent), clear: agent == nil ? [.agent] : nil)
        ]), as: .user)
    }

    @Test func anyNameCanBeGivenToANewOrAnExistingTaskAndRemoved() async throws {
        _ = try await bed.commands.execute(
            CreateTasks([NewTask(title: "Plan", fields: TaskFields(agent: " Claude Code "))]), as: .user)
        #expect(try await agent(of: "T-1") == "Claude Code")

        try await set("Codex", on: "T-1")
        #expect(try await agent(of: "T-1") == "Codex")

        try await set(nil, on: "T-1")
        #expect(try await agent(of: "T-1") == nil)
        try await set("Codex", on: "T-1")
        try await set(" ", on: "T-1")
        #expect(try await agent(of: "T-1") == nil)
    }

    @Test func anotherSpellingOfAKnownAgentIsThatAgent() async throws {
        try await bed.commands.noteConnectedAgent(named: "claude-code")
        try await bed.task("One")
        try await bed.task("Two")

        try await set("Claude-Code", on: "T-1")
        try await set("Codex", on: "T-2")
        #expect(try await agent(of: "T-1") == "claude-code")

        // Only this Task has the name, so its spelling can still be corrected.
        try await set("codex", on: "T-2")
        #expect(try await agent(of: "T-2") == "codex")
    }

    @Test func agentsThatConnectedChangedSomethingOrHaveATaskAreSuggested() async throws {
        #expect(try await suggestions().isEmpty)

        try await bed.commands.noteConnectedAgent(named: "Zed")
        try await bed.commands.noteConnectedAgent(named: "Zed")
        try await bed.commands.noteConnectedAgent(named: " ")
        try await bed.task("One")
        _ = try await bed.commands.execute(EditTask(task: "T-1", title: "Uno"), as: .agent(name: "claude"))
        _ = try await bed.commands.execute(EditTask(task: "T-1", title: "One"), as: .agent(name: nil))
        try await set("Codex", on: "T-1")

        #expect(try await suggestions() == ["claude", "Codex", "Zed"])
    }

    @Test func connectingIsNoChangeInTheActivityLog() async throws {
        try await bed.commands.noteConnectedAgent(named: "Claude")

        #expect(try await bed.commands.execute(ListActivityLog(), as: .user).isEmpty)
    }

    @Test func tasksAreFilteredAndGroupedByAgent() async throws {
        for title in ["One", "Two", "Three"] { try await bed.task(title) }
        try await bed.commands.noteConnectedAgent(named: "Zed")
        try await set("Claude", on: "T-1")
        try await set("Codex", on: "T-2")

        #expect(try await bed.titles(where: TaskCondition(.agent, .isOneOf, ["claude"])) == ["One"])
        #expect(try await bed.titles(where: TaskCondition(.agent, .isNot, ["Claude"])) == ["Two", "Three"])
        #expect(try await bed.titles(where: TaskCondition(.agent, .hasNone)) == ["Three"])
        #expect(try await bed.titles(where: TaskCondition(.agent, .hasAny)) == ["One", "Two"])
        #expect(try await bed.view(ViewQuery(grouping: .agent)).outline
            == ["Claude: One", "Codex: Two", "No Agent: Three"])
    }

    /// A name is not a record: a stored view keeps working when no Task has it any more.
    @Test @MainActor func filteringByAnUnknownNameFindsNothing() async throws {
        try await bed.task("One")

        #expect(try await bed.titles(where: TaskCondition(.agent, .isOneOf, ["Codex"])).isEmpty)
        #expect(try await bed.titles(where: TaskCondition(.agent, .isNot, ["Codex"])) == ["One"])
        let options = ViewOptionsModel(
            commands: bed.commands,
            settings: ViewSettings(query: ViewQuery(filter: TaskFilter(conditions: [
                TaskCondition(.agent, .isOneOf, ["Codex"])
            ]))))
        await options.load()
        #expect(options.conditions.map(\.text) == ["Agent is Codex"])
    }
}
