import Foundation
import MCP
import OrganaiserCore
@testable import OrganaiserMCP
import Testing

/// An Agent connects a repository, refreshes GitHub, and reads and removes links.
struct GitHubToolTests {
    @Test func anAgentReadsTheLinksOfATaskAndRemovesOne() async throws {
        let gitHub = FakeGitHubClient(), now = Date(timeIntervalSince1970: 1_800_000_000)
        let clock = FixedWallClock(now: now)
        await gitHub.set(
            [GitHubPullRequest(
                id: 1, number: 5, title: "Buy oat milk",
                address: try #require(URL(string: "https://github.com/a/b/pull/5")),
                branch: "home-1", targetBranch: "main", createdAt: now, updatedAt: now)],
            in: GitHubRepository(owner: "a", name: "b"))
        let commands = CommandLayer(
            store: InMemoryTrackerStore(), clock: clock, gitHub: GitHubReader(client: gitHub, clock: clock))
        _ = try await commands.execute(
            CreateProject(name: "Home", key: "HOME", starterTasks: ["Buy milk"]), as: .user)
        let (client, server) = try await connectAgent(to: commands)

        let connected = try await client.callTool(
            name: "connect_repository", arguments: ["projectKey": "HOME", "repository": "a/b"])
        #expect(!connected.isError)
        let refreshed = try await client.callTool(name: "refresh_github", arguments: [:])
        #expect(refreshed.text?.contains(#""changedLinks":1"#) == true)

        let task = try await client.callTool(name: "get_task", arguments: ["task": "HOME-1"])
        let json = try JSONSerialization.jsonObject(with: Data((task.text ?? "").utf8)) as? [String: Any]
        let link = try #require((json?["links"] as? [[String: Any]])?.first)
        #expect(link["title"] as? String == "Buy oat milk")
        #expect(link["state"] as? String == "open")
        #expect(link["isByCollaborator"] as? Bool == false)
        let id = try #require(link["id"] as? String)
        _ = try await client.callTool(name: "remove_github_link", arguments: ["link": .string(id)])
        let left = try await client.callTool(name: "list_github_links", arguments: ["task": "HOME-1"])
        #expect(left.text == "[]")
        await client.disconnect()
        await server.stop()
    }

    @Test func anAgentSwitchesIssuesOnAndReadsTheTaskTheyBecome() async throws {
        let gitHub = FakeGitHubClient(), now = Date(timeIntervalSince1970: 1_800_000_000)
        let clock = FixedWallClock(now: now)
        await gitHub.set(
            [GitHubIssue(
                id: 1, number: 5, title: "Oat milk is sold out",
                address: try #require(URL(string: "https://github.com/a/b/issues/5")), createdAt: now, updatedAt: now)],
            in: GitHubRepository(owner: "a", name: "b"))
        let commands = CommandLayer(
            store: InMemoryTrackerStore(), clock: clock, gitHub: GitHubReader(client: gitHub, clock: clock))
        _ = try await commands.execute(CreateProject(name: "Home", key: "HOME"), as: .user)
        _ = try await commands.execute(ConnectRepository(projectKey: "HOME", repository: "a/b"), as: .user)
        let (client, server) = try await connectAgent(to: commands)

        let switched = try await client.callTool(
            name: "set_issue_sync", arguments: ["projectKey": "HOME", "repository": "a/b", "isOn": true])
        #expect(!switched.isError)
        let synced = try await client.callTool(name: "sync_github_issues", arguments: [:])
        #expect(synced.text?.contains(#""newTasks":1"#) == true)
        let task = try await client.callTool(name: "get_task", arguments: ["task": "HOME-1"])
        let json = try JSONSerialization.jsonObject(with: Data((task.text ?? "").utf8)) as? [String: Any]
        #expect((json?["issue"] as? [String: Any])?["number"] as? Int == 5)
        await client.disconnect()
        await server.stop()
    }
}
