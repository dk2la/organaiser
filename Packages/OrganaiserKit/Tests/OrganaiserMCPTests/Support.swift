import Foundation
import MCP
import OrganaiserCore
@testable import OrganaiserMCP
import Testing

func makeCommandLayer() -> CommandLayer {
    CommandLayer(store: InMemoryTrackerStore(), clock: FixedWallClock(now: Date(timeIntervalSince1970: 1_800_000_000)))
}

/// An Agent connected to the organizer's MCP server over an in-memory transport.
func connectAgent(
    to commands: CommandLayer,
    catalog: [any Command.Type] = CommandCatalog.all,
    name: String = "Claude"
) async throws -> (Client, Server) {
    let server = try await OrganaiserMCPServer.makeServer(commands: commands, catalog: catalog)
    let (clientTransport, serverTransport) = InMemoryTransport.makePair()
    try await server.start(transport: serverTransport)
    let client = Client(name: name, version: "1.0.0")
    try await client.connect(transport: clientTransport)
    return (client, server)
}

extension Client {
    /// The text a tool answers; a tool error fails the test.
    @discardableResult
    func call(_ name: String, _ arguments: [String: Value] = [:]) async throws -> String {
        let result = try await callTool(name: name, arguments: arguments)
        #expect(!result.isError, "\(name): \(result.text ?? "")")
        return result.text ?? ""
    }
}

extension CallTool.Result {
    /// The text of the result's first content block.
    var text: String? {
        guard case .text(let text, _, _) = content.first else { return nil }
        return text
    }
}

/// A test-only command that fails with the given error, to check how errors reach the Agent.
struct FailingCommand: Command {
    static let name = "fail"
    static let summary = "Always fails."
    var error: String

    func execute(in context: inout CommandContext) throws(CommandError) {
        switch error {
        case "status": throw .validation(field: "status", message: "There is no Status “Doing”.")
        default: throw .notFound("Task ORG-99")
        }
    }
}
