import Foundation

/// Where Captures are kept on this device. Production: `FileCaptureStore`; tests: `InMemoryCaptureStore`.
public protocol CaptureStore: Sendable {
    /// All Captures, in any order.
    func load() async throws -> [Capture]
    /// Adds the Capture or replaces the one with the same id.
    func save(_ capture: Capture) async throws
}

/// A `CaptureStore` kept in memory, for tests and previews.
public actor InMemoryCaptureStore: CaptureStore {
    private var captures: [Capture.ID: Capture]

    public init(_ captures: [Capture] = []) {
        self.captures = Dictionary(uniqueKeysWithValues: captures.map { ($0.id, $0) })
    }

    public func load() async throws -> [Capture] {
        Array(captures.values)
    }

    public func save(_ capture: Capture) async throws {
        captures[capture.id] = capture
    }
}

/// Keeps Captures in one JSON file on this device.
public actor FileCaptureStore: CaptureStore {
    private let file: URL
    private var captures: [Capture.ID: Capture]?

    public init(file: URL) {
        self.file = file
    }

    public func load() async throws -> [Capture] {
        Array(try loaded().values)
    }

    public func save(_ capture: Capture) async throws {
        var updated = try loaded()
        updated[capture.id] = capture
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(Array(updated.values)).write(to: file, options: .atomic)
        captures = updated
    }

    private func loaded() throws -> [Capture.ID: Capture] {
        if let captures { return captures }
        var result: [Capture.ID: Capture] = [:]
        if FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) {
            for capture in try JSONDecoder().decode([Capture].self, from: Data(contentsOf: file)) {
                result[capture.id] = capture
            }
        }
        captures = result
        return result
    }
}
