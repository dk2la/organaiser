import Foundation
import MCP
import OrganaiserCore
@testable import OrganaiserMCP
import Testing

/// An Agent splits a Task into subtasks and reads them.
struct SubtaskToolTests {
    private func json(_ client: Client, _ tool: String, _ arguments: [String: Value]) async throws -> [String: Any] {
        let result = try await client.callTool(name: tool, arguments: arguments)
        #expect(!result.isError, "\(result.text ?? "")")
        return try #require(try JSONSerialization.jsonObject(with: Data((result.text ?? "").utf8)) as? [String: Any])
    }

    private func names(_ tasks: Any?) -> [String] {
        (tasks as? [[String: Any]] ?? []).map(name)
    }

    /// E.g. "ORG-1 Trip: Backlog".
    private func name(_ task: [String: Any]) -> String {
        let status = (task["status"] as? [String: Any])?["name"] as? String ?? ""
        let key = task["key"] as? [String: Any]
        return "\(key?["prefix"] ?? "")-\(key?["number"] ?? "") \(task["title"] ?? ""): \(status)"
    }

    @Test func anAgentCreatesATaskWithItsSubtasksInOneCallAndReadsThem() async throws {
        let commands = makeCommandLayer()
        let (client, server) = try await connectAgent(to: commands)
        _ = try await client.callTool(name: "create_project", arguments: ["name": "Trips", "key": "TRIP"])
        let created = try await client.callTool(name: "create_tasks", arguments: ["tasks": [[
            "title": "Rome", "projectKey": "TRIP", "subtasks": [
                ["title": "Flights", "status": "Done"],
                ["title": "Hotel", "subtasks": [["title": "Compare prices"]]]
            ]
        ]]])
        #expect(!created.isError)

        let hotel = try await json(client, "get_task", ["task": "TRIP-3"])
        let rome = try await json(client, "get_task", ["task": "TRIP-1"])
        let view = try await json(client, "list_tasks", ["grouping": "parent"])

        #expect(name(try #require(hotel["parent"] as? [String: Any])) == "TRIP-1 Rome: Backlog")
        #expect(names(hotel["subtasks"]) == ["TRIP-4 Compare prices: Backlog"])
        #expect(rome["parent"] == nil)
        #expect(names(rome["subtasks"]) == ["TRIP-2 Flights: Done", "TRIP-3 Hotel: Backlog"])
        #expect(rome["progress"] as? [String: Int] == ["completed": 1, "total": 2])
        #expect((view["groups"] as? [[String: Any]])?.map { $0["name"] as? String } == ["Rome", "Hotel", "No parent"])
        #expect(Set(names(view["parents"])) == ["TRIP-1 Rome: Backlog", "TRIP-3 Hotel: Backlog"])
        let progress = view["progress"] as? [String: [String: Int]]
        #expect(progress?[(rome["task"] as? [String: Any])?["id"] as? String ?? ""] == ["completed": 1, "total": 2])
        await client.disconnect()
        await server.stop()
    }

    @Test func aMistakeInASubtaskIsNamedInTheToolError() async throws {
        let (client, server) = try await connectAgent(to: makeCommandLayer())

        let result = try await client.callTool(name: "create_tasks", arguments: ["tasks": [
            ["title": "Rome", "subtasks": [["title": "Hotel", "status": "Booked"]]]
        ]])

        #expect(result.isError)
        #expect(result.text?.hasPrefix("tasks[0].subtasks[0] (Hotel): Tasks without a Project have no Status") == true)
        await client.disconnect()
        await server.stop()
    }

    @Test func anAgentSetsTheSwitchesOfAProjectAndSeesThem() async throws {
        let (client, server) = try await connectAgent(to: makeCommandLayer())
        _ = try await client.callTool(name: "create_project", arguments: ["name": "Trips", "key": "TRIP"])

        _ = try await json(client, "set_project_settings", ["projectKey": "TRIP", "closesParents": true])

        let details = try await json(client, "get_project", ["projectKey": "TRIP"])
        let project = try #require(details["project"] as? [String: Any])
        #expect(project["closesParents"] as? Bool == true)
        #expect(project["closesSubtasks"] as? Bool == false)
        await client.disconnect()
        await server.stop()
    }
}
