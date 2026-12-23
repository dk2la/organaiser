import Foundation
import MCP
import OrganaiserCore
@testable import OrganaiserMCP
import Testing

/// Agent access in settings: the MCP server listens on localhost only while it is turned on.
@MainActor
struct AgentAccessTests {
    private let defaults = UserDefaults(suiteName: "AgentAccessTests-\(UUID())") ?? .standard

    @Test func anAgentReachesTheCommandLayerOverLocalHTTPWhileItIsOn() async throws {
        let commands = makeCommandLayer()
        let access = AgentAccessModel(commands: commands, defaults: defaults, port: 0)

        await access.setEnabled(true)

        let endpoint = try #require(access.endpoint)
        #expect(endpoint.host() == "127.0.0.1")
        let client = Client(name: "Claude Code", version: "1.0.0")
        _ = try await client.connect(transport: HTTPClientTransport(endpoint: endpoint))
        let result = try await client.callTool(name: "create_task", arguments: ["title": "Buy milk"])
        #expect(!result.isError)
        let log = try await commands.execute(ListActivityLog(), as: .user)
        #expect(log.map(\.actor) == [.agent(name: "Claude Code")])
        await client.disconnect()
        await access.setEnabled(false)
    }

    @Test func anAgentThatOnlyConnectedIsSuggestedForTasks() async throws {
        let commands = makeCommandLayer()
        let access = AgentAccessModel(commands: commands, defaults: defaults, port: 0)
        await access.setEnabled(true)
        let endpoint = try #require(access.endpoint)

        let client = Client(name: "Claude Code", version: "1.0.0")
        _ = try await client.connect(transport: HTTPClientTransport(endpoint: endpoint))

        let agents = try await commands.execute(ListTaskProperties(), as: .user)[.agent]
        #expect(agents?.options.map(\.name) == ["Claude Code"])
        #expect(try await commands.execute(ListActivityLog(), as: .user).isEmpty)
        await client.disconnect()
        await access.setEnabled(false)
    }

    @Test func itListensOnTheLoopbackAddressOnly() async throws {
        let access = AgentAccessModel(commands: makeCommandLayer(), defaults: defaults, port: 0)

        await access.setEnabled(true)

        #expect(access.boundAddress == "127.0.0.1")
        await access.setEnabled(false)
    }

    @Test func aRequestForAnotherHostIsRefused() async throws {
        let access = AgentAccessModel(commands: makeCommandLayer(), defaults: defaults, port: 0)
        await access.setEnabled(true)
        let endpoint = try #require(access.endpoint)

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("evil.example", forHTTPHeaderField: "Host")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        request.httpBody = Data(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}"#.utf8)
        let (_, response) = try await URLSession.shared.data(for: request)

        #expect((response as? HTTPURLResponse)?.statusCode == 421)
        await access.setEnabled(false)
    }

    @Test func turningItOffStopsListening() async throws {
        let access = AgentAccessModel(commands: makeCommandLayer(), defaults: defaults, port: 0)
        await access.setEnabled(true)
        let endpoint = try #require(access.endpoint)

        await access.setEnabled(false)

        #expect(access.status == .off)
        #expect(access.endpoint == nil)
        await #expect(throws: URLError.self) {
            _ = try await URLSession.shared.data(from: endpoint)
        }
    }

    @Test func itIsOffUntilTurnedOnAndRemembersTheChoice() async throws {
        let first = AgentAccessModel(commands: makeCommandLayer(), defaults: defaults, port: 0)
        await first.restore()
        #expect(first.status == .off)

        await first.setEnabled(true)
        await first.setEnabled(false)
        await first.setEnabled(true)
        let second = AgentAccessModel(commands: makeCommandLayer(), defaults: defaults, port: 0)
        await second.restore()

        #expect(second.isEnabled)
        #expect(second.endpoint != nil)
        await first.setEnabled(false)
        await second.setEnabled(false)
    }

    @Test func aPortInUseIsShownAsAnError() async throws {
        let first = AgentAccessModel(commands: makeCommandLayer(), defaults: defaults, port: 0)
        await first.setEnabled(true)
        let port = try #require(first.endpoint?.port)

        let second = AgentAccessModel(commands: makeCommandLayer(), defaults: defaults, port: port)
        await second.setEnabled(true)

        #expect(second.status == .failed(
            "Port \(port) is already in use by another app. Quit it or turn Agent access off and on again later."))
        #expect(second.endpoint == nil)
        await first.setEnabled(false)
    }
}
