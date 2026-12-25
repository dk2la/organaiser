import Foundation
import OrganaiserCore
import Testing

struct ActivityLogTests {
    @Test func creatingATaskRecordsOneEntryByTheUser() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let commands = makeCommandLayer(now: now)

        let task = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)

        let log = try await commands.execute(ListActivityLog(), as: .user)
        #expect(log.count == 1)
        #expect(log.first?.actor == .user)
        #expect(log.first?.commandName == "create_task")
        #expect(log.first?.time == now)
        #expect(log.first?.arguments == #"{"title":"Buy milk"}"#)
        #expect(log.first?.changes.contains(RecordChange(before: nil, after: .task(task))) == true)
    }

    @Test func anAgentsChangeIsRecordedWithTheAgentAsActor() async throws {
        let commands = makeCommandLayer()

        _ = try await commands.execute(CreateTask(title: "From Claude"), as: .agent(name: "Claude Code"))

        let log = try await commands.execute(ListActivityLog(), as: .user)
        #expect(log.map(\.actor) == [.agent(name: "Claude Code")])
    }

    @Test func queriesAreNotRecorded() async throws {
        let commands = makeCommandLayer()

        _ = try await commands.execute(ListTasks(.board()), as: .user)
        _ = try await commands.execute(ListActivityLog(), as: .agent(name: nil))

        #expect(try await commands.execute(ListActivityLog(), as: .user).isEmpty)
    }

    @Test func theLogIsNewestFirstAndSurvivesARestart() async throws {
        let store = InMemoryTrackerStore()
        let clock = FixedWallClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let commands = CommandLayer(store: store, clock: clock)
        _ = try await commands.execute(CreateTask(title: "First"), as: .user)
        clock.advance(by: 60)
        _ = try await commands.execute(CreateTask(title: "Second"), as: .user)

        let log = try await CommandLayer(store: store, clock: clock).execute(ListActivityLog(), as: .user)

        #expect(log.map(\.arguments) == [#"{"title":"Second"}"#, #"{"title":"First"}"#])
    }
}
