import Foundation
import OrganaiserCore
import Testing

/// Changes the app makes by a rule: they name the rule, and only the Activity log undoes them.
struct AutomaticChangeTests {
    private let rollover = Actor.automatic(rule: .sprintRollover)

    private func log(_ commands: CommandLayer, _ filter: ActorFilter? = nil) async throws -> [ActivityEntry] {
        try await commands.execute(ListActivityLog(actor: filter), as: .user)
    }

    private func title(_ commands: CommandLayer) async throws -> String {
        try await commands.execute(GetTask(task: "T-1"), as: .user).task.title
    }

    @Test func theActivityLogNamesTheRuleAndCanShowOnlyAutomaticChanges() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Mine"), as: .user)
        _ = try await commands.execute(CreateTask(title: "By Claude"), as: .agent(name: "Claude"))
        _ = try await commands.execute(CreateTask(title: "By GitHub"), as: .automatic(rule: .gitHub))

        #expect(try await log(commands).first?.actor == .automatic(rule: .gitHub))
        #expect(AutomaticRule.gitHub.name == "GitHub")
        #expect(AutomaticRule.sprintRollover.name == "Sprint rollover")
        #expect(try await log(commands, .automatic).map(\.actor) == [.automatic(rule: .gitHub)])
        #expect(try await log(commands, .user).map(\.actor) == [.user])
        #expect(try await log(commands, .agent).map(\.actor) == [.agent(name: "Claude")])
    }

    @Test func undoingTheLastChangePassesOverAnAutomaticOne() async throws {
        let commands = makeCommandLayer()
        let task = try await commands.execute(CreateTask(title: "Mine"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Also mine"), as: .user)
        try await commands.execute(RetitleTask(taskID: task.id, title: "By the rule"), as: rollover)

        _ = try await commands.execute(UndoLastChange(), as: .user)

        #expect(try await title(commands) == "By the rule")
        #expect(try await commands.execute(ListTasks(), as: .user).count == 1)
        await #expect(throws: CommandError.self) {
            _ = try await commands.execute(UndoLastChange(), as: .user)
        }
        #expect(try await title(commands) == "By the rule")
    }

    @Test func aRuleCannotUndoTheUsersLastChange() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Mine"), as: .user)

        await #expect(throws: CommandError.self) {
            _ = try await commands.execute(UndoLastChange(), as: rollover)
        }

        #expect(try await title(commands) == "Mine")
    }

    @Test func theActivityLogUndoesAnAutomaticChange() async throws {
        let commands = makeCommandLayer()
        let task = try await commands.execute(CreateTask(title: "Mine"), as: .user)
        try await commands.execute(RetitleTask(taskID: task.id, title: "By the rule"), as: rollover)

        let entry = try #require(try await log(commands).first)
        try await commands.execute(UndoChange(entryID: entry.id), as: .user)

        #expect(try await title(commands) == "Mine")
    }

    /// Rules come with later versions: this one keeps the name of a rule it does not know.
    @Test func aRuleFromALaterVersionKeepsItsName() throws {
        let stored = Data(#"{"automatic":{"rule":"Close stale Tasks"}}"#.utf8)

        let actor = try JSONDecoder().decode(Actor.self, from: stored)

        #expect(actor == .automatic(rule: AutomaticRule(rawValue: "Close stale Tasks")))
        #expect(try JSONDecoder().decode(Actor.self, from: JSONEncoder().encode(actor)) == actor)
    }

    /// The version before automatic changes had an Actor of two cases. It cannot read such an entry, and skips it
    /// rather than showing it as somebody else's; once updated it fetches it (see `RefetchTests`).
    @Test func anOlderVersionDoesNotTakeAnAutomaticChangeForSomebodyElses() throws {
        enum OldActor: Codable { case user, agent(name: String?) }

        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(OldActor.self, from: JSONEncoder().encode(rollover))
        }
    }
}
