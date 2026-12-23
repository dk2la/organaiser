import Foundation
import MCP
import OrganaiserCore
@testable import OrganaiserMCP
import Testing

/// How an Agent sees and calls the commands that create and change several Tasks.
struct BulkCommandToolTests {
    /// The schema of one element of the tool's list argument.
    private func itemSchema(of tool: String, _ argument: String, on client: Client) async throws -> [String: Value] {
        let tool = try #require(try await client.listTools().tools.first { $0.name == tool })
        #expect(tool.inputSchema.objectValue?["required"] == [.string(argument)])
        let list = tool.inputSchema.objectValue?["properties"]?.objectValue?[argument]?.objectValue
        #expect(list?["type"] == "array")
        let item = try #require(list?["items"]?.objectValue)
        // A Task to create can hold others like it, so it is a definition.
        guard let name = item["$ref"]?.stringValue?.split(separator: "/").last else { return item }
        return try #require(tool.inputSchema.objectValue?["$defs"]?.objectValue?[String(name)]?.objectValue)
    }

    @Test func bothToolsDescribeEveryFieldOfAnItem() async throws {
        let (client, server) = try await connectAgent(to: makeCommandLayer())
        let fields: Set = [
            "projectKey", "status", "category", "description", "priority", "deadline", "plannedDate", "labels",
            "addLabels", "removeLabels", "estimate", "agent", "epic", "milestone", "sprint", "parent"
        ]

        let newTask = try await itemSchema(of: "create_tasks", "tasks", on: client)
        let update = try await itemSchema(of: "update_tasks", "updates", on: client)

        #expect(newTask["required"] == ["title"])
        #expect(update["required"] == ["task"])
        #expect(newTask["additionalProperties"] == false)
        #expect(update["additionalProperties"] == false)
        let newTaskFields = try #require(newTask["properties"]?.objectValue)
        let updateFields = try #require(update["properties"]?.objectValue)
        #expect(Set(newTaskFields.keys) == fields.union(["title", "note", "clear", "subtasks"]))
        #expect(Set(updateFields.keys) == fields.union(["task", "title", "clear"]))
        for (name, schema) in Array(newTaskFields) + Array(updateFields) {
            #expect(schema.objectValue?["description"]?.stringValue?.isEmpty == false, "\(name)")
        }
        #expect(newTaskFields["subtasks"]?.objectValue?["items"] == ["$ref": "#/$defs/NewTask"])
        #expect(updateFields["deadline"]?.objectValue?["format"] == "date")
        #expect(updateFields["clear"]?.objectValue?["items"]?.objectValue?["enum"]
            == ["projectKey", "description", "priority", "deadline", "plannedDate", "labels", "estimate", "agent",
                "epic", "milestone", "sprint", "parent"])
        await client.disconnect()
        await server.stop()
    }

    @Test func anAgentCreatesAndChangesTasksByNameAndKey() async throws {
        let commands = makeCommandLayer()
        let (client, server) = try await connectAgent(to: commands)
        _ = try await client.callTool(name: "create_project", arguments: ["name": "Work", "key": "WORK"])

        let created = try await client.callTool(name: "create_tasks", arguments: ["tasks": [
            ["title": "Plan", "projectKey": "WORK", "status": "To Do", "deadline": "2027-01-15"],
            ["title": "Buy milk", "priority": "urgent"]
        ]])
        #expect(try await commands.execute(GetTask(task: "T-1"), as: .user).task.priority == .urgent)
        let updated = try await client.callTool(name: "update_tasks", arguments: ["updates": [
            ["task": "WORK-1", "status": "Done", "priority": "urgent", "clear": ["deadline"]],
            ["task": "T-1", "priority": "high"]
        ]])

        #expect(!created.isError)
        #expect(!updated.isError)
        let plan = try await commands.execute(GetTask(task: "WORK-1"), as: .user)
        #expect(plan.status.name == "Done")
        #expect(plan.task.deadline == nil)
        #expect(plan.task.priority == .urgent)
        #expect(try await commands.execute(GetTask(task: "T-1"), as: .user).task.priority == .high)
        await client.disconnect()
        await server.stop()
    }

    @Test func anInvalidItemIsNamedInTheToolError() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        let (client, server) = try await connectAgent(to: commands)

        let unknown = try await client.callTool(name: "update_tasks", arguments: ["updates": [
            ["task": "T-1", "title": "Buy oat milk"], ["task": "T-9", "title": "Nothing"]
        ]])
        let mistyped = try await client.callTool(name: "update_tasks", arguments: ["updates": [
            ["task": "T-1", "clear": ["title"]]
        ]])

        #expect(unknown.isError)
        #expect(unknown.text == "updates[1] (T-9): The Task “T-9” was not found. Nothing was changed.")
        #expect(mistyped.isError)
        #expect(mistyped.text == """
            Invalid arguments for update_tasks: “updates[0].clear[0]” must be one of: \
            projectKey, description, priority, deadline, plannedDate, labels, estimate, agent, epic, \
            milestone, sprint, parent.
            """)
        #expect(try await commands.execute(GetTask(task: "T-1"), as: .user).task.title == "Buy milk")
        await client.disconnect()
        await server.stop()
    }
}
