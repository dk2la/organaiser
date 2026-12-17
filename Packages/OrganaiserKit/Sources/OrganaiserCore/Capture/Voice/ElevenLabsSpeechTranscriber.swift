import Foundation

/// A WebSocket carrying text messages, behind a protocol so the STT adapter is tested without network.
public protocol TranscriptionSocket: Sendable {
    func send(_ text: String) async throws
    /// The next message; throws once the socket is closed.
    func receive() async throws -> String
    func close() async
}

/// The production `SpeechTranscriber`: ElevenLabs Scribe realtime over a WebSocket (ADR 0003).
/// The API key is read from the `SecretStore` when a recording starts and never logged.
/// Audio goes out as base64 `input_audio_chunk` messages; the service settles segments on pauses
/// (`commit_strategy=vad`), and the last chunk commits whatever is left. After that the adapter
/// waits until the final segment has arrived and the socket goes quiet, at most `finishTimeout`.
public struct ElevenLabsSpeechTranscriber: SpeechTranscriber {
    public typealias Connector = @Sendable (URLRequest) async throws -> any TranscriptionSocket

    public static let endpoint = URL(string: "wss://api.elevenlabs.io/v1/speech-to-text/realtime")!
    /// The newer model; its multilingual mode follows Russian and English switching mid-sentence.
    public static let defaultModelID = "scribe_v3_live"

    private let secrets: any SecretStore
    private let modelID: String
    private let finishTimeout: Duration
    private let settleDelay: Duration
    private let connect: Connector

    public init(
        secrets: any SecretStore,
        modelID: String = Self.defaultModelID,
        finishTimeout: Duration = .seconds(5),
        settleDelay: Duration = .milliseconds(300),
        connect: @escaping Connector = Self.urlSessionConnector
    ) {
        self.secrets = secrets
        self.modelID = modelID
        self.finishTimeout = finishTimeout
        self.settleDelay = settleDelay
        self.connect = connect
    }

    public func transcribe(_ audio: AsyncThrowingStream<Data, Error>) -> AsyncThrowingStream<TranscriptUpdate, Error> {
        AsyncThrowingStream { continuation in
            let work = _Concurrency.Task {
                do {
                    try await run(audio: audio) { continuation.yield($0) }
                    continuation.finish()
                } catch let error as URLError {
                    continuation.finish(throwing: SpeechTranscriberError.connectionFailed(error.localizedDescription))
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in work.cancel() }
        }
    }

    private func run(
        audio: AsyncThrowingStream<Data, Error>,
        yield: @escaping @Sendable (TranscriptUpdate) -> Void
    ) async throws {
        guard let key = try secrets.secret(for: .elevenLabs), !key.isEmpty else {
            throw SpeechTranscriberError.missingAPIKey
        }
        let socket = try await connect(Self.urlRequest(apiKey: key, modelID: modelID))
        let progress = Progress()
        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask {
                    while true {
                        let message: String
                        do {
                            message = try await socket.receive()
                        } catch {
                            // The service may close the socket once the committed audio is transcribed.
                            if await progress.isCommitted { return }
                            throw error
                        }
                        guard let update = try Self.update(from: message) else { continue }
                        await progress.received(update)
                        yield(update)
                    }
                }
                group.addTask {
                    do {
                        try await send(audio, to: socket, progress: progress)
                    } catch {
                        // A closed socket usually follows a service error: let that error win.
                        try await _Concurrency.Task.sleep(for: .milliseconds(500))
                        throw error
                    }
                    try await waitUntilSettled(progress)
                }
                // The first to return ends the session: the sender once the last words are in, the
                // receiver when the service closes the socket after the commit.
                try await group.next()
                await socket.close()
                group.cancelAll()
            }
        } catch {
            await socket.close()
            throw error
        }
    }

    /// Sends every chunk; the last one commits the transcript. One chunk is held back so the
    /// commit can ride on real audio.
    private func send(
        _ audio: AsyncThrowingStream<Data, Error>,
        to socket: any TranscriptionSocket,
        progress: Progress
    ) async throws {
        var pending: Data?
        for try await chunk in audio {
            if let pending { try await socket.send(Self.chunkMessage(pending, commit: false)) }
            pending = chunk
        }
        guard let pending else { return }
        await progress.commitSent()
        try await socket.send(Self.chunkMessage(pending, commit: true))
    }

    /// Returns once a segment settled after the commit and nothing more arrived for `settleDelay`,
    /// or after `finishTimeout` (the live transcript still holds any unsettled words).
    private func waitUntilSettled(_ progress: Progress) async throws {
        guard await progress.isCommitted else { return }
        let clock = ContinuousClock()
        let deadline = clock.now + finishTimeout
        while clock.now < deadline {
            if await progress.isSettled(quietFor: settleDelay, clock: clock) { return }
            try await _Concurrency.Task.sleep(for: .milliseconds(20))
        }
    }

    // MARK: - Wire format

    /// The WebSocket handshake request.
    public static func urlRequest(apiKey: String, modelID: String) -> URLRequest {
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "model_id", value: modelID),
            URLQueryItem(name: "audio_format", value: "pcm_16000"),
            URLQueryItem(name: "commit_strategy", value: "vad"),
            // No language_code: the language is detected, and may change mid-sentence.
            URLQueryItem(name: "multilang_mode", value: "true")
        ]
        var request = URLRequest(url: components.url!)
        request.setValue(apiKey, forHTTPHeaderField: "xi-api-key")
        return request
    }

    /// One `input_audio_chunk` message.
    public static func chunkMessage(_ audio: Data, commit: Bool) -> String {
        let object: [String: Any] = [
            "message_type": "input_audio_chunk",
            "audio_base_64": audio.base64EncodedString(),
            "commit": commit,
            "sample_rate": AudioFormat.sampleRate
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: .sortedKeys) else { return "" }
        return String(bytes: data, encoding: .utf8) ?? ""
    }

    /// The transcript update in a service message; nil for messages that carry none
    /// (`session_started`, timestamps, warnings). Error messages throw.
    public static func update(from message: String) throws -> TranscriptUpdate? {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let decoded = try? decoder.decode(ServerMessage.self, from: Data(message.utf8)) else {
            return nil
        }
        if let error = decoded.error {
            throw SpeechTranscriberError.service(kind: decoded.messageType, message: error)
        }
        switch decoded.messageType {
        case "partial_transcript": return .partial(decoded.text ?? "")
        case "committed_transcript": return .committed(decoded.text ?? "")
        case "error", "auth_error", "quota_exceeded", "rate_limited", "commit_throttled", "transcriber_error",
             "input_error", "invalid_request", "session_time_limit_exceeded", "resource_exhausted", "queue_overflow",
             "unaccepted_terms", "chunk_size_exceeded", "insufficient_audio_activity":
            throw SpeechTranscriberError.service(kind: decoded.messageType, message: nil)
        default: return nil
        }
    }

    private struct ServerMessage: Decodable {
        let messageType: String
        let text: String?
        let error: String?
    }

    /// What the receiver has seen, for deciding when the last words are in.
    private actor Progress {
        private(set) var isCommitted = false
        private var settledAfterCommit = false
        private var lastMessage: ContinuousClock.Instant?

        func commitSent() { isCommitted = true }

        func received(_ update: TranscriptUpdate) {
            lastMessage = .now
            if isCommitted, case .committed = update { settledAfterCommit = true }
        }

        func isSettled(quietFor delay: Duration, clock: ContinuousClock) -> Bool {
            guard settledAfterCommit, let lastMessage else { return false }
            return clock.now - lastMessage >= delay
        }
    }

    // MARK: - URLSession

    /// Opens a `URLSessionWebSocketTask`.
    public static let urlSessionConnector: Connector = { request in
        let task = URLSession.shared.webSocketTask(with: request)
        task.resume()
        return URLSessionTranscriptionSocket(task: task)
    }
}

/// A `TranscriptionSocket` over `URLSessionWebSocketTask`.
struct URLSessionTranscriptionSocket: TranscriptionSocket {
    let task: URLSessionWebSocketTask

    func send(_ text: String) async throws {
        try await task.send(.string(text))
    }

    func receive() async throws -> String {
        switch try await task.receive() {
        case .string(let text): return text
        case .data(let data): return String(bytes: data, encoding: .utf8) ?? ""
        @unknown default: return ""
        }
    }

    func close() async {
        task.cancel(with: .normalClosure, reason: nil)
    }
}
