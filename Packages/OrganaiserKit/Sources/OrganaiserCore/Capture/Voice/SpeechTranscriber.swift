import Foundation

/// One message from a streaming speech-to-text service while the user speaks.
public enum TranscriptUpdate: Equatable, Sendable {
    /// The service's current guess for the words not settled yet; replaces the previous partial.
    case partial(String)
    /// A settled segment; appended to the transcript, and it replaces the partial.
    case committed(String)
}

/// The STT adapter (ADR 0003): turns a stream of recorded audio into transcript updates.
/// The update stream finishes after the audio stream finishes and the service has settled the
/// last words, so the caller stops recording and then waits for the stream to end.
/// Audio is 16 kHz mono 16-bit little-endian PCM (`AudioFormat.pcm16kMono`).
/// Production: `ElevenLabsSpeechTranscriber`; tests: `FakeSpeechTranscriber`.
public protocol SpeechTranscriber: Sendable {
    func transcribe(_ audio: AsyncThrowingStream<Data, Error>) -> AsyncThrowingStream<TranscriptUpdate, Error>
}

/// Why transcription failed. `localizedDescription` is shown to the user.
public enum SpeechTranscriberError: LocalizedError, Equatable, Sendable {
    case missingAPIKey
    /// The service answered with an error message (`kind` is its message type, e.g. `auth_error`).
    case service(kind: String, message: String?)
    case connectionFailed(String)

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            "There is no ElevenLabs API key. Add yours in Settings > Capture."
        case .service(kind: "auth_error", _):
            "ElevenLabs did not accept the API key. Check it in Settings > Capture."
        case .service(kind: "quota_exceeded", _):
            "The ElevenLabs quota is used up. Check your ElevenLabs plan."
        case .service(kind: "rate_limited", _), .service(kind: "commit_throttled", _):
            "ElevenLabs is busy right now. Try again in a moment."
        case .service(_, let message):
            "Speech recognition failed: \(message ?? "unknown error")."
        case .connectionFailed(let message):
            "Could not reach the speech recognition service: \(message)"
        }
    }
}
