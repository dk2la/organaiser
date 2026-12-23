import Foundation
import MCP
import OrganaiserCore
@testable import OrganaiserMCP
import Testing

/// How an Agent sees and calls the view query, with filters inside filters.
struct ListTasksToolTests {
    @Test func theSchemaDescribesNestedFiltersCompletely() async throws {
        let (client, server) = try await connectAgent(to: makeCommandLayer())
        let tool = try #require(try await client.listTools().tools.first { $0.name == "list_tasks" })
        let schema = try #require(tool.inputSchema.objectValue)
        let arguments = try #require(schema["properties"]?.objectValue)

        #expect(schema["required"] == nil)
        #expect(Set(arguments.keys)
            == ["filter", "grouping", "subgrouping", "ordering", "closed", "showsEmptyGroups"])
        #expect(arguments["filter"]?.objectValue?["$ref"] == "#/$defs/TaskFilter")
        #expect(arguments["grouping"]?.objectValue?["enum"]
            == [
                "project", "status", "statusCategory", "priority", "label", "epic", "milestone", "sprint",
                "deadline",
                "plannedDate", "agent", "parent", "today"
            ])
        let filter = try #require(schema["$defs"]?.objectValue?["TaskFilter"]?.objectValue)
        let parts = try #require(filter["properties"]?.objectValue)
        #expect(parts["match"]?.objectValue?["enum"] == ["all", "any"])
        #expect(parts["groups"]?.objectValue?["items"] == ["$ref": "#/$defs/TaskFilter"])
        let condition = try #require(parts["conditions"]?.objectValue?["items"]?.objectValue)
        #expect(condition["required"] == ["property", "operator"])
        let fields = try #require(condition["properties"]?.objectValue)
        #expect(fields["property"]?.objectValue?["enum"]?.arrayValue?.count == TaskProperty.allCases.count)
        #expect(fields["operator"]?.objectValue?["enum"]?.arrayValue?.count == FilterOperator.allCases.count)
        #expect(fields["values"]?.objectValue?["items"] == ["type": "string"])
        for (name, part) in Array(arguments) + Array(parts) + Array(fields) {
            #expect(part.objectValue?["description"]?.stringValue?.isEmpty == false, "\(name)")
        }
        await client.disconnect()
        await server.stop()
    }

    @Test func anAgentQueriesWithNestedGroups() async throws {
        let commands = makeCommandLayer()
        let (client, server) = try await connectAgent(to: commands)
        _ = try await client.callTool(name: "create_project", arguments: ["name": "Work", "key": "WORK"])
        _ = try await client.callTool(name: "create_tasks", arguments: ["tasks": [
            ["title": "Plan", "projectKey": "WORK", "priority": "urgent"],
            ["title": "Report", "projectKey": "WORK"],
            ["title": "Buy milk", "deadline": "2020-01-01"]
        ]])

        let result = try await client.callTool(name: "list_tasks", arguments: [
            "filter": [
                "match": "any",
                "conditions": [["property": "deadline", "operator": "before", "values": ["today"]]],
                "groups": [["conditions": [
                    ["property": "project", "operator": "is", "values": ["WORK"]],
                    ["property": "priority", "operator": "is", "values": ["urgent"]]
                ]]]
            ],
            "grouping": "project"
        ])

        let view = try JSONCoding.decoder.decode(ViewResult.self, from: Data((result.text ?? "").utf8))
        #expect(view.groups.map(\.name) == ["Work", "No Project"])
        #expect(view.groups.map { $0.tasks.map(\.title) } == [["Plan"], ["Buy milk"]])
        await client.disconnect()
        await server.stop()
    }

    @Test func anAgentGetsTheSameTodayListAsTheApps() async throws {
        let commands = makeCommandLayer()
        let (client, server) = try await connectAgent(to: commands)
        _ = try await client.callTool(name: "create_tasks", arguments: ["tasks": [
            ["title": "Report", "deadline": "2020-01-01"],
            ["title": "Call", "plannedDate": "2020-01-01"],
            ["title": "Taxes", "deadline": "2020-01-02"],
            ["title": "Someday"]
        ]])
        let moved = try await client.callTool(name: "reorder_tasks", arguments: ["tasks": ["T-3"], "before": "T-1"])
        #expect(!moved.isError)

        let result = try await client.callTool(name: "list_tasks", arguments: [
            "filter": ["conditions": [[
                "property": "today", "operator": "is", "values": ["overdue", "dueToday", "planned", "started"]
            ]]],
            "grouping": "today",
            "ordering": "priority"
        ])

        let view = try JSONCoding.decoder.decode(ViewResult.self, from: Data((result.text ?? "").utf8))
        #expect(view.groups.map { $0.tasks.map(\.title) } == [["Taxes", "Report"], ["Call"]])
        #expect(view.groups == (try await commands.execute(ListTasks(.today()), as: .user)).groups)
        await client.disconnect()
        await server.stop()
    }

    @Test func mistakesInsideAGroupAreExplained() async throws {
        let (client, server) = try await connectAgent(to: makeCommandLayer())

        let mistyped = try await client.callTool(name: "list_tasks", arguments: [
            "filter": ["groups": [["groups": [["conditions": [
                ["property": "priority", "operator": "is", "values": "urgent"]
            ]]]]]]
        ])
        let unknown = try await client.callTool(name: "list_tasks", arguments: [
            "filter": ["groups": [["conditions": [["property": "mood", "operator": "is", "values": ["good"]]]]]]
        ])

        #expect(mistyped.isError)
        #expect(mistyped.text == """
            Invalid arguments for list_tasks: “filter.groups[0].groups[0].conditions[0].values” must be a list.
            """)
        #expect(unknown.isError)
        #expect(unknown.text?.hasPrefix("Tasks have no property “mood”. Use one of: project, status,") == true)
        await client.disconnect()
        await server.stop()
    }
}
