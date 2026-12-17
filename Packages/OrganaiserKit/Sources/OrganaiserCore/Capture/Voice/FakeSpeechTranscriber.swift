import Foundation

/// A `SpeechTranscriber` for tests and previews: answers each audio chunk with the next scripted
/// update, and once the audio ends sends the `final` updates and finishes.
public final class FakeSpeechTranscriber: SpeechTranscriber, @unchecked Sendable {
    private let perChunk: [TranscriptUpdate]
    private let final: [TranscriptUpdate]
    private let failure: SpeechTranscriberError?
    private let failAfterChunks: Int
    private let lock = NSLock()
    private var bytes = 0

    /// - Parameters:
    ///   - failure: thrown after `failAfterChunks` chunks (0: as soon as transcription starts).
    public init(
        perChunk: [TranscriptUpdate] = [],
        final: [TranscriptUpdate] = [],
        failure: SpeechTranscriberError? = nil,
        failAfterChunks: Int = 0
    ) {
        self.perChunk = perChunk
        self.final = final
        self.failure = failure
        self.failAfterChunks = failAfterChunks
    }

    /// How many bytes of audio were received.
    public var receivedBytes: Int { lock.withLock { bytes } }

    public func transcribe(_ audio: AsyncThrowingStream<Data, Error>) -> AsyncThrowingStream<TranscriptUpdate, Error> {
        AsyncThrowingStream { continuation in
            let work = _Concurrency.Task {
                do {
                    if let failure, failAfterChunks == 0 { throw failure }
                    var count = 0
                    for try await chunk in audio {
                        lock.withLock { bytes += chunk.count }
                        if count < perChunk.count { continuation.yield(perChunk[count]) }
                        count += 1
                        if let failure, count == failAfterChunks { throw failure }
                    }
                    for update in final { continuation.yield(update) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in work.cancel() }
        }
    }
}
