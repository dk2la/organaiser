import Foundation
import NIOCore
import Observation
import OrganaiserCore

/// Agent access in the Mac app's settings: turns the local MCP server on and off.
///
/// The server listens on 127.0.0.1 only, so only apps on this Mac can reach it, and only while
/// the app runs. It is off until the user turns it on; the choice is remembered.
@MainActor
@Observable
public final class AgentAccessModel {
    public enum Status: Hashable, Sendable {
        case off
        case listening
        /// The server could not start; the message is shown in settings.
        case failed(String)
    }

    /// The fixed default port, so Agent configurations keep working across launches.
    public static let defaultPort = 47_821
    static let enabledKey = "agentAccess.enabled"

    public private(set) var status: Status = .off
    /// Whether the user turned Agent access on (it may still have failed to start).
    public private(set) var isEnabled: Bool

    private let commands: CommandLayer
    private let defaults: UserDefaults
    private let port: Int
    private let version: String
    private var server: LocalHTTPServer?

    public init(
        commands: CommandLayer,
        defaults: UserDefaults = .standard,
        port: Int = defaultPort,
        version: String = "0"
    ) {
        self.commands = commands
        self.defaults = defaults
        self.port = port
        self.version = version
        isEnabled = defaults.bool(forKey: Self.enabledKey)
    }

    /// The MCP endpoint while the server is listening, e.g. `http://127.0.0.1:47821/mcp`.
    public var endpoint: URL? {
        guard let server else { return nil }
        return URL(string: "http://\(LocalHTTPServer.host):\(server.port)\(LocalHTTPServer.path)")
    }

    /// The address the server is bound to while listening.
    var boundAddress: String? { server?.boundAddress }

    /// The command that adds this server to Claude Code.
    public var claudeCodeCommand: String {
        "claude mcp add --transport http organaiser \(endpointText)"
    }

    /// The endpoint as text, also while the server is off.
    public var endpointText: String {
        endpoint?.absoluteString ?? "http://\(LocalHTTPServer.host):\(port)\(LocalHTTPServer.path)"
    }

    /// Starts the server at app launch if the user left Agent access on.
    public func restore() async {
        if isEnabled { await start() }
    }

    public func setEnabled(_ enabled: Bool) async {
        isEnabled = enabled
        defaults.set(enabled, forKey: Self.enabledKey)
        if enabled { await start() } else { await stop() }
    }

    private func start() async {
        await stop()
        let commands = commands
        let version = version
        do {
            server = try await LocalHTTPServer.start(port: port) {
                try await OrganaiserMCPServer.makeServer(commands: commands, version: version)
            }
            status = .listening
        } catch let error as IOError where error.errnoCode == EADDRINUSE {
            status = .failed(
                "Port \(port) is already in use by another app. Quit it or turn Agent access off and on again later.")
        } catch {
            status = .failed("The MCP server could not start: \(error.localizedDescription)")
        }
    }

    private func stop() async {
        await server?.stop()
        server = nil
        status = .off
    }
}
