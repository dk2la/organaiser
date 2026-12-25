import Foundation
import MCP
import OrganaiserCore
@testable import OrganaiserMCP
import Testing

/// The MCP server's contract (spec #3): every command is a tool with a schema, and a tool call
/// reaches the command layer as the Agent.
struct MCPContractTests {
    @Test func everyCommandIsAToolWithASchema() async throws {
        let (client, server) = try await connectAgent(to: makeCommandLayer())

        let tools = try await client.listTools().tools

        #expect(Set(tools.map(\.name)) == Set(CommandCatalog.all.map { $0.name }))
        for tool in tools {
            #expect(tool.inputSchema.objectValue?["type"] == "object", "\(tool.name)")
            #expect(tool.inputSchema.objectValue?["properties"]?.objectValue != nil, "\(tool.name)")
            #expect(tool.description?.isEmpty == false, "\(tool.name)")
        }
        await client.disconnect()
        await server.stop()
    }

    @Test func aToolSchemaNamesItsArguments() async throws {
        let (client, server) = try await connectAgent(to: makeCommandLayer())

        let createTask = try #require(try await client.listTools().tools.first { $0.name == "create_task" })

        let schema = createTask.inputSchema.objectValue
        #expect(schema?["required"] == ["title"])
        #expect(schema?["additionalProperties"] == false)
        #expect(schema?["properties"]?.objectValue?["title"]?.objectValue?["type"] == "string")
        #expect(createTask.annotations.readOnlyHint == false)
        await client.disconnect()
        await server.stop()
    }

    @Test func queriesAreMarkedReadOnly() async throws {
        let (client, server) = try await connectAgent(to: makeCommandLayer())

        let listTasks = try #require(try await client.listTools().tools.first { $0.name == "list_tasks" })

        #expect(listTasks.annotations.readOnlyHint == true)
        await client.disconnect()
        await server.stop()
    }

    @Test func aToolCallRunsAsTheAgentAndShowsUpInTheActivityLog() async throws {
        let commands = makeCommandLayer()
        let (client, server) = try await connectAgent(to: commands, name: "Claude Code")

        let result = try await client.callTool(name: "create_task", arguments: ["title": "Buy milk"])

        #expect(!result.isError)
        #expect(result.text?.contains("Buy milk") == true)
        let log = try await commands.execute(ListActivityLog(actor: .agent), as: .user)
        #expect(log.map(\.actor) == [.agent(name: "Claude Code")])
        #expect(log.map(\.commandName) == ["create_task"])
        await client.disconnect()
        await server.stop()
    }

    @Test func anAgentAddsAStatusToACategoryAndCancelsATask() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        let (client, server) = try await connectAgent(to: commands)
        let tool = try #require(try await client.listTools().tools.first { $0.name == "create_status" })
        let category = tool.inputSchema.objectValue?["properties"]?.objectValue?["category"]?.objectValue
        #expect(category?["enum"] == ["backlog", "unstarted", "started", "completed", "canceled"])

        let created = try await client.callTool(
            name: "create_status", arguments: ["name": "Dropped", "category": "canceled"])
        let status = try JSONDecoder().decode(Status.self, from: Data((created.text ?? "").utf8))
        let moved = try await client.callTool(
            name: "move_task", arguments: ["task": "T-1", "statusID": .string(status.id.uuidString)])

        #expect(status.category == .canceled)
        #expect(!moved.isError)
        #expect(try await commands.execute(GetTask(task: "T-1"), as: .user).task.canceledAt != nil)
        await client.disconnect()
        await server.stop()
    }

    @Test func anAgentReadsADateInWords() async throws {
        let (client, server) = try await connectAgent(to: makeCommandLayer())
        let tool = try #require(try await client.listTools().tools.first { $0.name == "read_date" })
        #expect(tool.inputSchema.objectValue?["required"] == ["text"])
        #expect(tool.annotations.readOnlyHint == true)

        let result = try await client.callTool(name: "read_date", arguments: ["text": "25 декабря 2028"])
        let nothing = try await client.callTool(name: "read_date", arguments: ["text": "milk"])

        #expect(!result.isError)
        let matches = try JSONDecoder().decode([DateMatch].self, from: Data((result.text ?? "").utf8))
        #expect(matches == [DateMatch(day: Day(year: 2028, month: 12, day: 25), label: "Mon, Dec 25, 2028")])
        #expect(!nothing.isError)
        #expect(try JSONDecoder().decode([DateMatch].self, from: Data((nothing.text ?? "").utf8)).isEmpty)
        await client.disconnect()
        await server.stop()
    }

    @Test func anAgentWorksWithTheStatusesOfAProject() async throws {
        let commands = makeCommandLayer()
        let (client, server) = try await connectAgent(to: commands)
        _ = try await client.callTool(name: "create_project", arguments: ["name": "Work", "key": "WORK"])
        _ = try await client.callTool(name: "create_task", arguments: ["title": "Plan", "projectKey": "WORK"])
        _ = try await client.callTool(
            name: "create_status", arguments: ["name": "Doing", "category": "started", "projectKey": "WORK"])

        let listed = try await client.callTool(name: "list_statuses", arguments: ["projectKey": "WORK"])
        let refused = try await client.callTool(
            name: "move_task", arguments: ["task": "WORK-1", "statusID": .string(Status.defaults[2].id.uuidString)])
        let moved = try await client.callTool(
            name: "move_task", arguments: ["task": "WORK-1", "category": "completed"])

        let statuses = try JSONDecoder().decode([Status].self, from: Data((listed.text ?? "").utf8))
        #expect(statuses.map(\.name) == ["Backlog", "To Do", "In Progress", "Doing", "Done", "Canceled"])
        #expect(refused.isError)
        #expect(refused.text?.contains("projectKey WORK") == true)
        #expect(!moved.isError)
        #expect(try await commands.execute(GetTask(task: "WORK-1"), as: .user).status == statuses[4])
        await client.disconnect()
        await server.stop()
    }

    @Test func queryResultsAreJSON() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        let (client, server) = try await connectAgent(to: commands)

        let result = try await client.callTool(
            name: "list_tasks", arguments: ["grouping": "status", "showsEmptyGroups": true])

        let json = try JSONSerialization.jsonObject(with: Data((result.text ?? "").utf8)) as? [String: Any]
        let groups = json?["groups"] as? [[String: Any]]
        #expect(groups?.count == Status.defaults.count)
        await client.disconnect()
        await server.stop()
    }

    @Test func argumentsUseTheirJSONTypes() async throws {
        let commands = makeCommandLayer()
        let (client, server) = try await connectAgent(to: commands)
        _ = try await client.callTool(name: "create_task", arguments: ["title": "Buy milk"])
        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)

        let undo = try await client.callTool(name: "undo_change", arguments: ["entryID": .string(entry.id.uuidString)])
        let filtered = try await client.callTool(name: "list_activity_log", arguments: ["actor": "agent"])

        #expect(!undo.isError)
        #expect(!filtered.isError)
        let board = try await commands.execute(ListTasks(.board()), as: .user)
        #expect(board.groups.allSatisfy { $0.tasks.isEmpty })
        await client.disconnect()
        await server.stop()
    }
}

/// Typed command errors reach the Agent as tool errors with the command's own message.
struct MCPErrorTests {
    @Test func anUnknownRecordIsAClearToolError() async throws {
        let (client, server) = try await connectAgent(to: makeCommandLayer())

        let result = try await client.callTool(
            name: "undo_change", arguments: ["entryID": .string(UUID().uuidString)])

        #expect(result.isError)
        #expect(result.text == "The Activity log entry was not found.")
        await client.disconnect()
        await server.stop()
    }

    @Test func aValidationErrorIsAClearToolError() async throws {
        let (client, server) = try await connectAgent(to: makeCommandLayer())

        let result = try await client.callTool(name: "create_task", arguments: ["title": "  "])

        #expect(result.isError)
        #expect(result.text == "A Task needs a title.")
        await client.disconnect()
        await server.stop()
    }

    @Test(arguments: [
        ("status", "There is no Status “Doing”."),
        ("key", "Task ORG-99 was not found.")
    ])
    func everyCommandErrorReachesTheAgentWithItsMessage(error: String, message: String) async throws {
        let (client, server) = try await connectAgent(to: makeCommandLayer(), catalog: [FailingCommand.self])

        let result = try await client.callTool(name: "fail", arguments: ["error": .string(error)])

        #expect(result.isError)
        #expect(result.text == message)
        await client.disconnect()
        await server.stop()
    }

    @Test func aMissingArgumentNamesIt() async throws {
        let (client, server) = try await connectAgent(to: makeCommandLayer())

        let result = try await client.callTool(name: "create_task", arguments: [:])

        #expect(result.isError)
        #expect(result.text == "Invalid arguments for create_task: “title” is missing.")
        await client.disconnect()
        await server.stop()
    }

    @Test func aWronglyTypedArgumentNamesIt() async throws {
        let (client, server) = try await connectAgent(to: makeCommandLayer())

        let result = try await client.callTool(name: "list_activity_log", arguments: ["actor": "robot"])

        #expect(result.isError)
        #expect(result.text
            == "Invalid arguments for list_activity_log: “actor” must be one of: user, agent, automatic.")
        await client.disconnect()
        await server.stop()
    }
}
