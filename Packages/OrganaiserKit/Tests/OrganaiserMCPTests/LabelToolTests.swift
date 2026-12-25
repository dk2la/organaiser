import MCP
import OrganaiserCore
@testable import OrganaiserMCP
import Testing

/// How an Agent manages labels and sets them by name.
struct LabelToolTests {
    @Test func anAgentManagesLabelsAndSetsThemByName() async throws {
        let commands = makeCommandLayer()
        let (client, server) = try await connectAgent(to: commands)
        try await client.call("create_project", ["name": "Work", "key": "WORK"])
        #expect(try await client.call("create_label", ["name": "Bug", "color": "red"]).contains(#""color":"red""#))
        try await client.call("create_label", ["name": "Design", "projectKey": "WORK"])
        try await client.call("create_tasks", ["tasks": [
            ["title": "Plan", "projectKey": "WORK", "labels": ["design", "bug"]], ["title": "Buy milk"]
        ]])
        try await client.call("update_tasks", ["updates": [
            ["task": "WORK-1", "removeLabels": ["Bug"]], ["task": "T-1", "addLabels": ["Bug"]]
        ]])
        try await client.call("edit_label", ["label": "Bug", "name": "Defect"])
        #expect(try await client.call("list_labels").contains("Defect"))
        let found = try await client.call("list_tasks", ["filter": ["conditions": [
            ["property": "label", "operator": "includesAny", "values": ["Defect"]]
        ]]])
        #expect(found.contains("Buy milk"))
        #expect(!found.contains("Plan"))
        #expect(try await commands.execute(GetTask(task: "WORK-1"), as: .user).labels.map(\.name) == ["Design"])
        try await client.call("delete_label", ["label": "Design", "projectKey": "WORK"])
        #expect(try await commands.execute(ListLabels(), as: .user).map(\.name) == ["Defect"])
        await client.disconnect()
        await server.stop()
    }

    @Test func theColorsAndEveryArgumentAreDescribed() async throws {
        let (client, server) = try await connectAgent(to: makeCommandLayer())
        let tools = try await client.listTools().tools

        for name in ["list_labels", "create_label", "edit_label", "delete_label"] {
            let tool = try #require(tools.first { $0.name == name })
            let arguments = try #require(tool.inputSchema.objectValue?["properties"]?.objectValue)
            for (argument, schema) in arguments {
                #expect(schema.objectValue?["description"]?.stringValue?.isEmpty == false, "\(name) \(argument)")
            }
            if let color = arguments["color"] {
                #expect(color.objectValue?["enum"]?.arrayValue?.count == LabelColor.allCases.count)
            }
        }
        await client.disconnect()
        await server.stop()
    }
}
