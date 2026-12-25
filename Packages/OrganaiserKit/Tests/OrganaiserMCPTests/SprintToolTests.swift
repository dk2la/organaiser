import MCP
import OrganaiserCore
@testable import OrganaiserMCP
import Testing

/// How an Agent sets up sprints and plans one.
struct SprintToolTests {
    @Test func anAgentSetsUpSprintsAndPlansOne() async throws {
        let commands = makeCommandLayer()
        let (client, server) = try await connectAgent(to: commands)
        for key in ["WORK", "HOME"] {
            try await client.call("create_project", ["name": .string(key), "key": .string(key)])
        }
        try await client.call("create_tasks", ["tasks": [
            ["title": "Plan", "projectKey": "WORK"], ["title": "Build", "projectKey": "WORK"],
            ["title": "Paint", "projectKey": "HOME"]
        ]])

        let sprints = try await client.call("set_up_sprints", [
            "projectKey": "WORK", "isOn": true, "weeks": 1, "startDay": "monday", "upcomingSprints": 3
        ])
        #expect(sprints.contains(#""name":"Sprint 1""#))
        try await client.call("update_tasks", ["updates": [
            ["task": "WORK-1", "sprint": "next"], ["task": "WORK-2", "sprint": "next"]
        ]])

        #expect(try await client.call("list_sprints", ["projectKey": "work"]).contains(#""scope":2"#))
        // The same numbers as the graph shows the user.
        let next = try await client.call("get_sprint", ["projectKey": "WORK", "sprint": "next"])
        #expect(next.contains(#""scope":2"#))
        let found = try await client.call("list_tasks", [
            "filter": ["conditions": [["property": "sprint", "operator": "is", "values": ["next"]]]],
            "grouping": "sprint"
        ])
        #expect(found.contains("Plan"))
        #expect(!found.contains("Paint"))
        try await client.call("update_tasks", ["updates": [["task": "WORK-2", "clear": ["sprint"]]]])
        #expect(try await commands.execute(GetTask(task: "WORK-2"), as: .user).sprint == nil)
        let log = try await commands.execute(ListActivityLog(actor: .agent), as: .user)
        #expect(log.contains { $0.summary == "Switched on the sprints of Project WORK" })

        // Nothing about sprints where there are none.
        let home = try await client.call("list_tasks", [
            "filter": ["conditions": [["property": "project", "operator": "is", "values": ["HOME"]]]]
        ])
        for text in [home, try await client.call("get_task", ["task": "HOME-1"])] {
            #expect(!text.lowercased().contains("sprint"))
        }
        await client.disconnect()
        await server.stop()
    }
}
