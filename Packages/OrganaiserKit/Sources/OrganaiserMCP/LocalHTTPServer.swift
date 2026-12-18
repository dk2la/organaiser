import Foundation
import MCP
@preconcurrency import NIOCore
@preconcurrency import NIOHTTP1
@preconcurrency import NIOPosix
import Synchronization

/// An HTTP server on the loopback interface (127.0.0.1) only, serving the MCP endpoint at `/mcp`.
/// Other machines cannot reach it. Adapted from the swift-sdk `Examples/http-server` NIO adapter.
final class LocalHTTPServer: Sendable {
    static let host = "127.0.0.1"
    static let path = "/mcp"

    private let endpoint: MCPEndpoint
    private let serverChannel: any Channel
    private let connections: Connections

    /// The port the server listens on (the bound one when started with port 0).
    let port: Int
    /// The IP address the server is bound to.
    let boundAddress: String

    private init(endpoint: MCPEndpoint, serverChannel: any Channel, connections: Connections) {
        self.endpoint = endpoint
        self.serverChannel = serverChannel
        self.connections = connections
        port = serverChannel.localAddress?.port ?? 0
        boundAddress = serverChannel.localAddress?.ipAddress ?? ""
    }

    /// Starts listening on `127.0.0.1:port`; port 0 picks a free port.
    static func start(
        port: Int, makeServer: @escaping @Sendable () async throws -> Server
    ) async throws -> LocalHTTPServer {
        let endpoint = MCPEndpoint(makeServer: makeServer)
        try await endpoint.start()
        let connections = Connections()
        let bootstrap = ServerBootstrap(group: MultiThreadedEventLoopGroup.singleton)
            .serverChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
            .childChannelInitializer { channel in
                connections.insert(channel)
                channel.closeFuture.whenComplete { _ in connections.remove(channel) }
                return channel.pipeline.configureHTTPServerPipeline().flatMap {
                    channel.pipeline.addHandler(HTTPHandler(endpoint: endpoint))
                }
            }
        do {
            let channel = try await bootstrap.bind(host: host, port: port).get()
            return LocalHTTPServer(endpoint: endpoint, serverChannel: channel, connections: connections)
        } catch {
            await endpoint.stop()
            throw error
        }
    }

    /// Stops listening, ends every MCP session and closes open connections.
    func stop() async {
        try? await serverChannel.close()
        await endpoint.stop()
        let open = connections.all
        for channel in open { try? await channel.close() }
    }

    /// The open connections, so `stop()` can close them.
    private final class Connections: Sendable {
        private let channels = Mutex<[ObjectIdentifier: any Channel]>([:])
        var all: [any Channel] { channels.withLock { Array($0.values) } }
        func insert(_ channel: any Channel) { channels.withLock { $0[ObjectIdentifier(channel)] = channel } }
        func remove(_ channel: any Channel) { channels.withLock { $0[ObjectIdentifier(channel)] = nil } }
    }
}

/// Converts NIO requests to `HTTPRequest`, and `HTTPResponse` back, including SSE streams.
private final class HTTPHandler: ChannelInboundHandler, @unchecked Sendable {
    typealias InboundIn = HTTPServerRequestPart
    typealias OutboundOut = HTTPServerResponsePart

    /// The largest request body accepted.
    static let maxBodySize = 4 << 20

    private let endpoint: MCPEndpoint
    private var head: HTTPRequestHead?
    private var body = ByteBuffer()
    private var bodyTooLarge = false
    private var task: _Concurrency.Task<Void, Never>?

    init(endpoint: MCPEndpoint) { self.endpoint = endpoint }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        switch unwrapInboundIn(data) {
        case .head(let requestHead):
            head = requestHead
            body.clear()
            bodyTooLarge = false
        case .body(var chunk):
            guard !bodyTooLarge else { return }
            guard body.readableBytes + chunk.readableBytes <= Self.maxBodySize else {
                bodyTooLarge = true
                body.clear()
                return
            }
            body.writeBuffer(&chunk)
        case .end:
            guard let head else { return }
            nonisolated(unsafe) let context = context
            if bodyTooLarge {
                let response = HTTPResponse.error(statusCode: 413, .invalidRequest("Request body too large"))
                task = _Concurrency.Task {
                    await self.write(response, version: head.version, context: context)
                    context.eventLoop.execute { context.close(promise: nil) }
                }
                return
            }
            let request = makeRequest(head)
            let endpoint = endpoint
            task = _Concurrency.Task {
                let response: HTTPResponse = if request.path == LocalHTTPServer.path {
                    await endpoint.handle(request)
                } else {
                    .error(statusCode: 404, .invalidRequest("Not Found"))
                }
                await self.write(response, version: head.version, context: context)
            }
        }
    }

    /// The client went away: cancel the response, which ends its SSE stream.
    func channelInactive(context: ChannelHandlerContext) {
        task?.cancel()
        context.fireChannelInactive()
    }

    private func makeRequest(_ head: HTTPRequestHead) -> HTTPRequest {
        let bytes = body.readableBytes > 0 ? body.getBytes(at: body.readerIndex, length: body.readableBytes) : nil
        let path = String(head.uri.split(separator: "?").first ?? "")
        return HTTPRequest(
            method: head.method.rawValue, headerFields: Array(head.headers), body: bytes.map { Data($0) },
            path: path)
    }

    private func write(_ response: HTTPResponse, version: HTTPVersion, context: ChannelHandlerContext) async {
        nonisolated(unsafe) let context = context
        let responseHead = HTTPResponseHead(
            version: version, status: HTTPResponseStatus(statusCode: response.statusCode),
            headers: HTTPHeaders(response.headers.map { ($0.key, $0.value) }))
        // Each write completes before the next event is read, so a slow client slows the stream down.
        let send: @Sendable (HTTPServerResponsePart) async throws -> Void = { part in
            try await context.eventLoop.flatSubmit {
                context.writeAndFlush(self.wrapOutboundOut(part))
            }.get()
        }
        do {
            try await send(.head(responseHead))
            switch response.body {
            case .empty:
                break
            case .data(let data):
                try await send(.body(.byteBuffer(ByteBuffer(bytes: data))))
            case .stream(let events):
                for try await chunk in events { try await send(.body(.byteBuffer(ByteBuffer(bytes: chunk)))) }
            }
        } catch {}  // The stream or a write failed: end the response.
        context.eventLoop.execute {
            context.writeAndFlush(self.wrapOutboundOut(.end(nil)), promise: nil)
        }
    }
}
