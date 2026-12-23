import Foundation
import MCP
import OrganaiserCore
@testable import OrganaiserMCP
import Testing

/// A misspelled or misplaced argument is an error that names it, at every depth, instead of being ignored.
struct UnknownArgumentTests {
    private func error(_ tool: String, _ arguments: [String: Value]) async throws -> String? {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        let entries = try await commands.execute(ListActivityLog(), as: .user).count
        let (client, server) = try await connectAgent(to: commands)
        let result = try await client.callTool(name: tool, arguments: arguments)
        #expect(result.isError)
        #expect(try await commands.execute(ListActivityLog(), as: .user).count == entries)
        await client.disconnect()
        await server.stop()
        return result.text
    }

    @Test func anItemOfABulkCallIsNamed() async throws {
        let update = try await error("update_tasks", ["updates": [
            ["task": "T-1", "title": "Buy oat milk"], ["task": "T-1", "dueDate": "2026-12-31"]
        ]])
        let subtask = try await error("create_tasks", ["tasks": [
            ["title": "Trip", "subtasks": [["title": "Hotel"], ["title": "Flights", "prority": "high"]]]
        ]])

        #expect(update?.hasPrefix(
            "Invalid arguments for update_tasks: “updates[1].dueDate” is not an argument; use only: ") == true)
        #expect(update?.contains("deadline") == true)
        #expect(subtask?.contains("“tasks[0].subtasks[1].prority” is not an argument") == true)
    }

    @Test func aFilterIsNotSilentlyLeftOut() async throws {
        let top = try await error("list_tasks", ["filters": ["conditions": []]])
        let nested = try await error("list_tasks", ["filter": ["groups": [["conditions": [
            ["property": "priority", "operator": "is", "value": "high"]
        ]]]]])

        #expect(top == """
            Invalid arguments for list_tasks: “filters” is not an argument; use only: \
            filter, grouping, subgrouping, ordering, closed, showsEmptyGroups.
            """)
        #expect(nested?.contains("“filter.groups[0].conditions[0].value” is not an argument") == true)
    }

    @Test func aSavedViewIsNotStoredWithAKeyThatMeansNothing() async throws {
        let settings = try await error("create_saved_view", ["name": "Mine", "settings": ["sorting": "manual"]])
        let query = try await error(
            "create_saved_view", ["name": "Mine", "settings": ["query": ["groupBy": "priority"]]])

        #expect(settings?.contains("“settings.sorting” is not an argument") == true)
        #expect(query?.contains("“settings.query.groupBy” is not an argument") == true)
    }

    @Test func aToolWithoutArgumentsTakesNone() async throws {
        #expect(try await error("list_calendars", ["all": true])
            == "Invalid arguments for list_calendars: “all” is not an argument; there are none here.")
    }

    /// Only what an Agent sends is checked, not what is stored.
    @Test func aSavedViewFromALaterVersionStillLoads() async throws {
        let settings = try JSONDecoder().decode(ViewSettings.self, from: Data(
            #"{"density":"high","query":{"snoozed":true}}"#.utf8))
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateSavedView(name: "Later", settings: settings), as: .user)
        let (client, server) = try await connectAgent(to: commands)

        let views = try await client.callTool(name: "list_saved_views", arguments: [:])
        let tasks = try await client.callTool(name: "list_saved_view_tasks", arguments: ["view": "Later"])

        #expect(!views.isError)
        #expect(views.text?.contains("snoozed") == true)
        #expect(!tasks.isError)
        await client.disconnect()
        await server.stop()
    }
}
