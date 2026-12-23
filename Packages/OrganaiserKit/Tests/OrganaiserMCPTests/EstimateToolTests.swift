import MCP
import OrganaiserCore
@testable import OrganaiserMCP
import Testing

/// How an Agent works with estimates.
struct EstimateToolTests {
    @Test func anAgentSwitchesEstimatesOnSetsThemAndReadsSums() async throws {
        let (client, server) = try await connectAgent(to: makeCommandLayer())
        func call(_ name: String, _ arguments: [String: Value]) async throws -> String {
            let result = try await client.callTool(name: name, arguments: arguments)
            #expect(!result.isError, "\(name): \(result.text ?? "")")
            return result.text ?? ""
        }
        _ = try await call("create_project", ["name": "Work", "key": "WORK"])
        _ = try await call("create_project", ["name": "Home", "key": "HOME"])

        let project = try await call("set_project_settings", [
            "projectKey": "WORK", "usesEstimates": true, "estimateScale": "tShirt"
        ])
        #expect(project.contains(#""estimateScale":"tShirt""#))
        _ = try await call("create_tasks", ["tasks": [
            ["title": "Plan", "projectKey": "WORK", "estimate": 5], ["title": "Build", "projectKey": "WORK"],
            ["title": "Paint", "projectKey": "HOME"]
        ]])
        _ = try await call("update_tasks", ["updates": [["task": "WORK-2", "estimate": 3]]])

        #expect(try await call("get_task", ["task": "WORK-2"]).contains(#""estimate":{"name":"M","points":3}"#))
        #expect(try await call("list_tasks", ["grouping": "project"]).contains(#""points":8"#))
        let large = try await call("list_tasks", [
            "filter": ["conditions": [["property": "estimate", "operator": "is", "values": ["L"]]]]
        ])
        #expect(large.contains("Plan"))
        #expect(!large.contains("Build"))
        // Nothing about estimates where there are none.
        let home = try await call("list_tasks", [
            "filter": ["conditions": [["property": "project", "operator": "is", "values": ["HOME"]]]]
        ])
        for text in [home, try await call("get_task", ["task": "HOME-1"])] {
            #expect(!text.lowercased().contains("estimate"))
            #expect(!text.contains("oints"))
        }
        let refused = try await client.callTool(
            name: "update_tasks", arguments: ["updates": [["task": "HOME-1", "estimate": 3]]])
        #expect(refused.isError)
        #expect(refused.text?.contains("Project HOME does not use estimates.") == true)
        await client.disconnect()
        await server.stop()
    }
}
