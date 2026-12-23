import Foundation
import MCP
import OrganaiserCore
@testable import OrganaiserMCP
import Testing

/// An Agent adds and removes Relations by Task key and reads them with a Task.
struct RelationToolTests {
    private func relations(_ client: Client, _ task: String) async throws -> [[String: Any]] {
        let result = try await client.callTool(name: "get_task", arguments: ["task": .string(task)])
        let json = try JSONSerialization.jsonObject(with: Data((result.text ?? "").utf8))
        return try #require((json as? [String: Any])?["relations"] as? [[String: Any]])
    }

    @Test func anAgentAddsReadsAndRemovesRelations() async throws {
        let commands = makeCommandLayer()
        for title in ["Buy milk", "Bake", "Bake a cake"] {
            _ = try await commands.execute(CreateTask(title: title), as: .user)
        }
        let (client, server) = try await connectAgent(to: commands)

        let added = try await client.callTool(
            name: "add_relation", arguments: ["task": "T-2", "kind": "blockedBy", "others": ["T-1"]])
        #expect(!added.isError)
        let marked = try await client.callTool(
            name: "add_relation", arguments: ["task": "T-3", "kind": "duplicateOf", "others": ["T-2"]])
        #expect(!marked.isError)

        let ofBake = try await relations(client, "T-2")
        #expect(ofBake.map { $0["kind"] as? String } == ["blockedBy", "duplicatedBy"])
        #expect(ofBake.map { $0["title"] as? String } == ["Buy milk", "Bake a cake"])
        #expect(ofBake.map { ($0["status"] as? [String: Any])?["name"] as? String } == ["Backlog", "Duplicate"])
        #expect(ofBake.map { ($0["key"] as? [String: Any])?["number"] as? Int } == [1, 3])
        #expect(try await relations(client, "T-1").map { $0["kind"] as? String } == ["blocks"])

        let removed = try await client.callTool(
            name: "remove_relation", arguments: ["task": "T-1", "kind": "blocks", "others": ["T-2"]])
        #expect(!removed.isError)
        #expect(try await relations(client, "T-1").isEmpty)

        let refused = try await client.callTool(
            name: "add_relation", arguments: ["task": "T-2", "kind": "duplicateOf", "others": ["T-3"]])
        #expect(refused.isError)
        #expect(refused.text?.contains("T-3 is itself a duplicate of T-2") == true)
        await client.disconnect()
        await server.stop()
    }
}
