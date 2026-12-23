import MCP
import OrganaiserCore
@testable import OrganaiserMCP
import Testing

/// How an Agent manages Saved views and runs one by name.
struct SavedViewToolTests {
    @Test func anAgentCreatesEditsRunsListsAndDeletesAView() async throws {
        let commands = makeCommandLayer()
        let (client, server) = try await connectAgent(to: commands)
        func call(_ name: String, _ arguments: [String: Value]) async throws -> String {
            let result = try await client.callTool(name: name, arguments: arguments)
            #expect(!result.isError, "\(name): \(result.text ?? "")")
            return try #require(result.text)
        }
        _ = try await call("create_project", ["name": "Work", "key": "WORK"])
        _ = try await call("create_tasks", ["tasks": [
            ["title": "Report", "projectKey": "WORK", "priority": "high"], ["title": "Buy milk"]
        ]])

        let created = try await call("create_saved_view", [
            "name": "Work", "icon": "work", "isPinned": true,
            "settings": ["layout": "board", "query": ["grouping": "status", "filter": ["conditions": [
                ["property": "project", "operator": "is", "values": ["WORK"]]
            ]]]]
        ])
        #expect(created.contains(#""icon":"work""#))
        let tasks = try await call("list_saved_view_tasks", ["view": "work"])
        #expect(tasks.contains("Report") && !tasks.contains("Buy milk"))

        _ = try await call("edit_saved_view", ["view": "Work", "name": "Job"])
        _ = try await call("duplicate_saved_view", ["view": "Job"])
        _ = try await call("move_saved_view", ["view": "Job 2", "before": "Job"])
        let views = try await commands.execute(ListSavedViews(), as: .user)
        #expect(views.map(\.name) == ["Job 2", "Job"])
        #expect(views.allSatisfy { $0.settings.effectiveLayout == .board })
        _ = try await call("delete_saved_view", ["view": "Job"])
        #expect(try await call("list_saved_views", [:]).contains("Job 2"))
        #expect(try await commands.execute(ListActivityLog(actor: .agent), as: .user).count == 7)
        await client.disconnect()
        await server.stop()
    }

    @Test func everyArgumentIsDescribedAlsoInsideTheSettings() async throws {
        for command in [
            CreateSavedView.self, EditSavedView.self, MoveSavedView.self, DuplicateSavedView.self,
            DeleteSavedView.self, ListSavedViewTasks.self
        ] as [any Command.Type] {
            #expect(undescribed(try ArgumentSchema.arguments(of: command)) == [], "\(command.name)")
        }
    }
}

/// The names of the properties without a description, at any depth.
func undescribed(_ schema: ArgumentSchema) -> [String] {
    switch schema {
    case .object(let properties):
        properties.flatMap { ($0.description == nil ? [$0.name] : []) + undescribed($0.schema) }
    case .array(let items): undescribed(items)
    case .definition(_, let schema): undescribed(schema)
    case .string, .integer, .number, .boolean, .oneOf, .reference: []
    }
}
