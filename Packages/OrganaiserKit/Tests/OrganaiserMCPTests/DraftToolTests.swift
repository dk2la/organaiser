import MCP
import OrganaiserCore
@testable import OrganaiserMCP
import Testing

/// How an Agent keeps drafts and creates Tasks from them.
struct DraftToolTests {
    @Test func anAgentSavesListsCreatesAndDeletesDrafts() async throws {
        let commands = makeCommandLayer()
        let (client, server) = try await connectAgent(to: commands)
        #expect(try await client.call("save_draft", ["description": "Call them", "projectKey": "NOPE"])
            .contains(#""dropped":["projectKey"]"#))
        #expect(try await client.call("save_draft", ["priority": "high"]) == "null")
        let draft = try #require(try await commands.execute(ListDrafts(), as: .user).first)
        let id = Value.string(draft.id.uuidString)

        try await client.call("save_draft", ["draft": id, "title": "Call", "priority": "high"])
        #expect(try await client.call("list_drafts", [:]).contains(#""title":"Call""#))
        #expect(try await client.call("create_task_from_draft", ["draft": id]).contains(#""title":"Call""#))
        #expect(try await commands.execute(GetTask(task: "T-1"), as: .user).task.priority == .high)
        #expect(try await client.call("list_drafts", [:]) == "[]")

        try await client.call("save_draft", ["title": "Other"])
        let other = try #require(try await commands.execute(ListDrafts(), as: .user).first)
        try await client.call("delete_draft", ["draft": .string(other.id.uuidString)])
        #expect(try await commands.execute(ListDrafts(), as: .user).isEmpty)
        await client.disconnect()
        await server.stop()
    }

    @Test func everyArgumentIsDescribed() throws {
        for command in [SaveDraft.self, CreateTaskFromDraft.self, DeleteDraft.self] as [any Command.Type] {
            #expect(undescribed(try ArgumentSchema.arguments(of: command)) == [], "\(command.name)")
        }
        guard case .object(let properties) = try ArgumentSchema.arguments(of: SaveDraft.self) else { return }
        #expect(properties.allSatisfy { !$0.isRequired })
    }
}
