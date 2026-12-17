import Foundation
import OrganaiserCore
import Testing

struct ActivityLogFilterTests {
    private func makeMixedLog() async throws -> CommandLayer {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Mine"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Claude's"), as: .agent(name: "Claude"))
        _ = try await commands.execute(CreateTask(title: "Unnamed agent's"), as: .agent(name: nil))
        return commands
    }

    @Test func filteringByTheUserShowsOnlyTheUsersChanges() async throws {
        let commands = try await makeMixedLog()

        let log = try await commands.execute(ListActivityLog(actor: .user), as: .user)

        #expect(log.map(\.arguments) == [#"{"title":"Mine"}"#])
    }

    @Test func filteringByAgentShowsOnlyAgentChanges() async throws {
        let commands = try await makeMixedLog()

        let log = try await commands.execute(ListActivityLog(actor: .agent), as: .user)

        #expect(Set(log.map(\.actor)) == [.agent(name: "Claude"), .agent(name: nil)])
    }

    @Test func withoutAFilterEveryChangeIsListed() async throws {
        let commands = try await makeMixedLog()

        #expect(try await commands.execute(ListActivityLog(), as: .user).count == 3)
    }
}
