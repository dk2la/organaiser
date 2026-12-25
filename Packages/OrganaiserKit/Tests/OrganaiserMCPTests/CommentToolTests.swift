import Foundation
import MCP
import OrganaiserCore
@testable import OrganaiserMCP
import Testing

/// An Agent comments on a Task and reads it with its timeline in one call.
struct CommentToolTests {
    private func json(_ result: CallTool.Result) throws -> [String: Any] {
        #expect(!result.isError)
        return try #require(try JSONSerialization.jsonObject(with: Data((result.text ?? "").utf8)) as? [String: Any])
    }

    @Test func readingATaskReturnsItsCommentsAndChanges() async throws {
        let clock = FixedWallClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let commands = CommandLayer(store: InMemoryTrackerStore(), clock: clock)
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        let (client, server) = try await connectAgent(to: commands)
        clock.advance(by: 60)
        let created = try json(try await client.callTool(
            name: "create_comment", arguments: ["task": "T-1", "text": "**Two** packs"]))
        clock.advance(by: 60)
        _ = try await commands.execute(MoveTask(task: "T-1", category: .started), as: .automatic(rule: .gitHub))
        clock.advance(by: 60)
        let edited = try json(try await client.callTool(
            name: "edit_comment",
            arguments: ["comment": .string(try #require(created["id"] as? String)), "text": "**Three** packs"]))

        let task = try json(try await client.callTool(name: "get_task", arguments: ["task": "T-1"]))

        let timeline = try #require(task["timeline"] as? [String: Any])
        let items = try #require(timeline["items"] as? [[String: Any]])
        #expect(timeline["omitted"] as? Int == 0)
        #expect(items.map { $0["kind"] as? String } == ["change", "comment", "change"])
        #expect(items.map { $0["text"] as? String }
            == ["Created the Task", "**Three** packs", "Moved from “Backlog” to “In Progress”"])
        #expect(items[1]["id"] as? String == edited["id"] as? String)
        #expect(items[1]["editedAt"] != nil)
        let agent = (items[1]["actor"] as? [String: Any])?["agent"] as? [String: Any]
        #expect(agent?["name"] as? String == "Claude")
        let rule = (items[2]["actor"] as? [String: Any])?["automatic"] as? [String: Any]
        #expect(rule?["rule"] as? String == "GitHub")
        await client.disconnect()
        await server.stop()
    }
}
