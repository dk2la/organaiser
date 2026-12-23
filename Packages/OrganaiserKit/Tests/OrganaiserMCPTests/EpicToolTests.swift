import MCP
import OrganaiserCore
@testable import OrganaiserMCP
import Testing

/// How an Agent plans with epics and milestones, by name.
struct EpicToolTests {
    @Test func anAgentCreatesAnEpicWithMilestonesPutsTasksInItAndReadsItsProgress() async throws {
        let commands = makeCommandLayer()
        let (client, server) = try await connectAgent(to: commands)
        try await client.call("create_project", ["name": "Work", "key": "WORK"])
        try await client.call("create_epic", [
            "name": "Launch", "projectKey": "WORK", "state": "inProgress", "targetDay": "2027-03-01",
            "milestones": [["name": "Alpha"], ["name": "Beta", "day": "2027-02-01"]]
        ])
        try await client.call("create_tasks", ["tasks": [
            ["title": "Plan", "projectKey": "WORK", "epic": "launch", "milestone": "alpha", "status": "Done"],
            ["title": "Build", "projectKey": "WORK", "epic": "launch"], ["title": "Rest", "projectKey": "WORK"]
        ]])
        try await client.call("update_tasks", ["updates": [["task": "WORK-3", "milestone": "Beta"]]])

        let epic = try await client.call("get_epic", ["epic": "Launch"])
        #expect(epic.contains(#""progress":{"completed":1,"total":3}"#))
        #expect(epic.contains(#""startDay":"2027-01-15""#))
        #expect(try await client.call("list_epics", ["projectKey": "work"]).contains("Launch"))
        #expect(try await client.call("get_task", ["task": "WORK-3"]).contains(#""name":"Beta""#))
        let found = try await client.call("list_tasks", [
            "filter": ["conditions": [["property": "milestone", "operator": "is", "values": ["Alpha"]]]],
            "grouping": "epic"
        ])
        #expect(found.contains("Plan"))
        #expect(!found.contains("Build"))

        try await client.call("edit_epic", ["epic": "Launch", "state": "completed", "clear": ["targetDay"]])
        try await client.call("create_milestone", ["epic": "Launch", "name": "Final"])
        try await client.call("edit_milestone", ["milestone": "Final", "name": "Release"])
        try await client.call("move_milestone", ["milestone": "Release", "position": 0])
        try await client.call("delete_milestone", ["milestone": "Alpha"])
        try await client.call("move_epic", ["epic": "Launch", "position": 0])
        let details = try await commands.execute(GetEpic(epic: "Launch"), as: .user)
        #expect(details.milestones.map(\.milestone.name) == ["Release", "Beta"])
        #expect(details.epic.targetDay == nil)
        try await client.call("delete_epic", ["epic": "Launch"])
        #expect(try await commands.execute(GetTask(task: "WORK-1"), as: .user).epic == nil)
        await client.disconnect()
        await server.stop()
    }

    @Test func everyArgumentIsDescribedAlsoThoseOfMilestones() async throws {
        let (client, server) = try await connectAgent(to: makeCommandLayer())
        let tools = try await client.listTools().tools.filter {
            $0.name.contains("epic") || $0.name.contains("milestone")
        }
        #expect(tools.count == 10)

        func check(_ schema: Value?, _ path: String) {
            for (name, property) in schema?.objectValue?["properties"]?.objectValue ?? [:] {
                #expect(property.objectValue?["description"]?.stringValue?.isEmpty == false, "\(path).\(name)")
                check(property.objectValue?["items"], "\(path).\(name)")
            }
        }
        for tool in tools { check(tool.inputSchema, tool.name) }
        await client.disconnect()
        await server.stop()
    }
}
