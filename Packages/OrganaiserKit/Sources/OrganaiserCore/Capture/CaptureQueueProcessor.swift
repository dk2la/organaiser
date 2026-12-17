import Foundation
import Network

/// Whether the device has a network, behind a protocol so tests never depend on it.
/// Production: `NWPathNetworkMonitor`; tests: `FakeNetworkMonitor`.
public protocol NetworkMonitor: Sendable {
    /// Yields true when the network is available and false when it is not, starting with the current state.
    func availability() async -> AsyncStream<Bool>
}

/// Processes queued Captures by themselves: each time the network is (back) available, the queued
/// audio is transcribed and its Proposals are made. Call `run()` once at launch; it runs until cancelled.
public struct CaptureQueueProcessor: Sendable {
    private let service: CaptureService
    private let network: any NetworkMonitor

    public init(service: CaptureService, network: any NetworkMonitor) {
        self.service = service
        self.network = network
    }

    public func run() async {
        var wasOnline = false
        for await online in await network.availability() {
            defer { wasOnline = online }
            guard online, !wasOnline else { continue }
            await service.processQueue()
        }
    }
}

/// The device's network as the system reports it.
public struct NWPathNetworkMonitor: NetworkMonitor {
    public init() {}

    public func availability() async -> AsyncStream<Bool> {
        AsyncStream { continuation in
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { path in
                continuation.yield(path.status == .satisfied)
            }
            continuation.onTermination = { _ in monitor.cancel() }
            monitor.start(queue: DispatchQueue(label: "com.dk2la.organaiser.network"))
        }
    }
}

/// A `NetworkMonitor` for tests: the test switches the network on and off.
public actor FakeNetworkMonitor: NetworkMonitor {
    private var online: Bool?
    private var continuations: [AsyncStream<Bool>.Continuation] = []

    public init(online: Bool? = nil) {
        self.online = online
    }

    public func availability() -> AsyncStream<Bool> {
        let (stream, continuation) = AsyncStream<Bool>.makeStream()
        if let online { continuation.yield(online) }
        continuations.append(continuation)
        return stream
    }

    public func set(online: Bool) {
        self.online = online
        for continuation in continuations { continuation.yield(online) }
    }
}
