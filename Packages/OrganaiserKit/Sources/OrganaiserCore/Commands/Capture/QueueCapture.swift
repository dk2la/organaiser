import Foundation

/// Keeps audio recorded without a network as a queued Capture. Its audio must already be in the
/// pipeline's audio store on this device; `retry_capture` (or queue processing) transcribes it later.
/// Not an MCP tool: an Agent cannot record audio.
public struct QueueCapture: Command {
    public static let name = "queue_capture"

    /// The id of the new Capture, under which its audio was saved.
    public var capture: Capture.ID

    public init(capture: Capture.ID) {
        self.capture = capture
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Capture {
        guard context.state.captures[capture] == nil else { return try context.state.requireCapture(capture) }
        let queued = Capture(id: capture, transcript: "", createdAt: context.now, status: .queued)
        context.state.captures[queued.id] = queued
        return queued
    }
}
