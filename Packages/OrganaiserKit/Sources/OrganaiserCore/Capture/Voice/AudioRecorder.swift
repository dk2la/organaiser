import Foundation

/// The microphone, behind a protocol so tests never touch it. `start()` returns the recorded
/// audio as 16 kHz mono 16-bit little-endian PCM chunks; the stream finishes on `stop()`.
/// Production: `MicrophoneRecorder`; tests: `FakeAudioRecorder`.
public protocol AudioRecorder: Sendable {
    /// Asks for microphone access when the user has not decided yet; true when it is allowed.
    func requestPermission() async -> Bool
    func start() async throws -> AsyncThrowingStream<Data, Error>
    func stop() async
}

/// The audio format every `AudioRecorder` produces and every `SpeechTranscriber` expects.
public enum AudioFormat {
    public static let sampleRate = 16_000
    /// About 100 ms of audio.
    public static let chunkBytes = 3_200
}

/// An `AudioRecorder` for tests: the test sends the chunks the "microphone" hears.
public actor FakeAudioRecorder: AudioRecorder {
    private let permission: Bool
    private var continuation: AsyncThrowingStream<Data, Error>.Continuation?
    /// How often recording was started.
    public private(set) var startCount = 0

    public init(permission: Bool = true) {
        self.permission = permission
    }

    public var isRecording: Bool { continuation != nil }

    public func requestPermission() async -> Bool { permission }

    public func start() async throws -> AsyncThrowingStream<Data, Error> {
        let (stream, continuation) = AsyncThrowingStream<Data, Error>.makeStream()
        self.continuation = continuation
        startCount += 1
        return stream
    }

    /// Delivers one chunk of recorded audio.
    public func send(_ chunk: Data) {
        continuation?.yield(chunk)
    }

    public func stop() async {
        continuation?.finish()
        continuation = nil
    }
}
