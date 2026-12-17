import Foundation
import MCP

/// Routes HTTP requests to MCP servers, serving both protocol eras on one endpoint
/// (swift-sdk docs/protocol.md, "Routing both eras on one endpoint"):
/// stateless 2026-07-28 requests go to one shared server; handshake-era requests go to the
/// session their `Mcp-Session-Id` names, and `initialize` opens a new session.
/// Adapted from the SDK's `Examples/http-server`.
actor MCPEndpoint {
    private struct Session {
        let server: Server
        let transport: StatefulHTTPServerTransport
        var lastUsed = Date()
        /// Requests whose response, or SSE stream, has not ended.
        var inFlight = 0
    }

    static let maxSessions = 100
    static let idleTimeout: TimeInterval = 600

    private let makeServer: @Sendable () async throws -> Server
    private let stateless: StatelessHTTPServerTransport
    private var statelessServer: Server?
    private var sessions: [String: Session] = [:]
    /// `initialize` requests whose session is not stored yet; they count toward the limit.
    private var pendingSessions = 0
    private var reaper: _Concurrency.Task<Void, Never>?
    private var isStopped = false

    /// Only loopback Host and Origin headers are accepted (DNS-rebinding protection).
    private static var originValidator: OriginValidator { .localhost() }

    init(makeServer: @escaping @Sendable () async throws -> Server) {
        self.makeServer = makeServer
        stateless = StatelessHTTPServerTransport(validators: [
            Self.originValidator,
            AcceptHeaderValidator(mode: .requiresJSON),
            ContentTypeValidator(),
            ProtocolVersionValidator()
        ])
    }

    func start() async throws {
        let server = try await makeServer()
        try await server.start(transport: stateless)
        statelessServer = server
        reaper = _Concurrency.Task { await self.reapIdleSessions() }
    }

    /// Stops every server; open streams end and later requests are refused.
    func stop() async {
        isStopped = true
        reaper?.cancel()
        await statelessServer?.stop()
        for session in sessions.values { await session.server.stop() }
        sessions.removeAll()
    }

    func handle(_ request: HTTPRequest) async -> HTTPResponse {
        guard !isStopped else { return .error(statusCode: 503, .internalError("Agent access is turned off")) }
        if request.statelessProtocolVersion != nil {
            return await stateless.handleRequest(request)
        }
        if let id = request.value(forHeader: HTTPHeaderName.sessionID) {
            guard let session = sessions[id] else {
                return .error(statusCode: 404, .invalidRequest("Session not found"))
            }
            sessions[id]?.lastUsed = Date()
            sessions[id]?.inFlight += 1
            let response = await session.transport.handleRequest(request)
            if request.method == "DELETE", response.statusCode == 200 {
                await close(id)
                return response
            }
            return tracked(response) { await self.finished(id) }
        }
        return await openSession(with: request)
    }

    /// Only a POST `initialize` without a session opens one; its transport checks Host and Origin.
    private func openSession(with request: HTTPRequest) async -> HTTPResponse {
        guard request.method == "POST", Self.isInitialize(request.body) else {
            return .error(statusCode: 400, .invalidRequest("Missing Mcp-Session-Id; send initialize first"))
        }
        let transport = StatefulHTTPServerTransport(validators: [
            Self.originValidator,
            AcceptHeaderValidator(mode: .requiresEventStream),
            ContentTypeValidator(),
            ProtocolVersionValidator(),
            SessionValidator()
        ])
        guard sessions.count + pendingSessions < Self.maxSessions else {
            return .error(statusCode: 503, .internalError("Too many sessions"))
        }
        pendingSessions += 1
        defer { pendingSessions -= 1 }
        let server: Server
        do {
            server = try await makeServer()
            try await server.start(transport: transport)
        } catch {
            return .error(statusCode: 500, .internalError(error.localizedDescription))
        }
        let response = await transport.handleRequest(request)
        if let id = response.headers[HTTPHeaderName.sessionID], case .stream = response.body {
            sessions[id] = Session(server: server, transport: transport, inFlight: 1)
            return tracked(response) { await self.finished(id) }
        }
        await server.stop()
        return response
    }

    private static func isInitialize(_ body: Data?) -> Bool {
        guard let body, let message = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else {
            return false
        }
        return message["method"] as? String == "initialize"
    }

    /// Calls `onEnd` when the response, or its SSE stream, ends.
    private nonisolated func tracked(
        _ response: HTTPResponse, onEnd: @escaping @Sendable () async -> Void
    ) -> HTTPResponse {
        guard case .stream(let events) = response.body else {
            _Concurrency.Task { await onEnd() }
            return response
        }
        let (forwarded, continuation) = AsyncThrowingStream<Data, any Error>.makeStream()
        let forwarding = _Concurrency.Task {
            do {
                for try await chunk in events { continuation.yield(chunk) }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
            await onEnd()
        }
        continuation.onTermination = { _ in forwarding.cancel() }
        var copy = response
        copy.body = .stream(forwarded)
        return copy
    }

    private func finished(_ id: String) {
        sessions[id]?.inFlight -= 1
        sessions[id]?.lastUsed = Date()
    }

    private func close(_ id: String) async {
        await sessions.removeValue(forKey: id)?.server.stop()
    }

    /// Closes sessions with nothing in flight and no request for 10 minutes.
    private func reapIdleSessions() async {
        while !_Concurrency.Task.isCancelled {
            do {
                try await _Concurrency.Task.sleep(for: .seconds(60))
            } catch {
                break
            }
            for id in Array(sessions.keys) {
                guard let session = sessions[id], session.inFlight == 0,
                      Date().timeIntervalSince(session.lastUsed) > Self.idleTimeout
                else { continue }
                await close(id)
            }
        }
    }
}
