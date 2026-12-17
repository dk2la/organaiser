import Foundation
import OrganaiserCore
import Testing

/// The ElevenLabs Scribe realtime adapter, talking to a fake WebSocket: no network.
struct ElevenLabsSpeechTranscriberTests {
    private let secrets = InMemorySecretStore([.elevenLabs: "xi-test-key"])

    @Test func theRequestCarriesTheKeyAndAsksForMultilingual16kHzAudio() throws {
        let request = ElevenLabsSpeechTranscriber.urlRequest(apiKey: "xi-test-key", modelID: "scribe_v3_live")

        #expect(request.value(forHTTPHeaderField: "xi-api-key") == "xi-test-key")
        let components = try #require(request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) })
        #expect(components.scheme == "wss")
        #expect(components.host == "api.elevenlabs.io")
        #expect(components.path == "/v1/speech-to-text/realtime")
        let query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        #expect(query == [
            "model_id": "scribe_v3_live",
            "audio_format": "pcm_16000",
            "commit_strategy": "vad",
            "multilang_mode": "true"
        ])
    }

    @Test func audioIsSentAsBase64ChunksAndTheLastOneCommitsTheTranscript() async throws {
        let socket = FakeTranscriptionSocket(
            messages: [#"{"message_type":"session_started","session_id":"s1","config":{}}"#],
            replies: [
                #"{"message_type":"partial_transcript","text":"Купить"}"#,
                #"{"message_type":"committed_transcript","text":"Купить молоко."}"#,
                #"{"message_type":"partial_transcript","text":"and call"}"#
            ],
            afterCommit: [#"{"message_type":"committed_transcript","text":"and call mum."}"#])
        let transcriber = ElevenLabsSpeechTranscriber(secrets: secrets, connect: { _ in socket })

        let updates = try await collect(transcriber.transcribe(audio([Data([1, 2]), Data([3]), Data([4, 5, 6])])))

        #expect(updates == [
            .partial("Купить"), .committed("Купить молоко."), .partial("and call"), .committed("and call mum.")
        ])
        let sent = try await socket.sent.map(decodeChunk)
        #expect(sent == [
            Chunk(audio: Data([1, 2]).base64EncodedString(), commit: false),
            Chunk(audio: Data([3]).base64EncodedString(), commit: false),
            Chunk(audio: Data([4, 5, 6]).base64EncodedString(), commit: true)
        ])
        #expect(await socket.isClosed)
    }

    @Test func withoutAKeyNothingIsConnected() async throws {
        let socket = FakeTranscriptionSocket()
        let transcriber = ElevenLabsSpeechTranscriber(secrets: InMemorySecretStore(), connect: { _ in socket })

        await #expect(throws: SpeechTranscriberError.missingAPIKey) {
            _ = try await collect(transcriber.transcribe(audio([Data([1])])))
        }
        #expect(await socket.sent.isEmpty)
    }

    @Test func aServiceErrorEndsTranscriptionWithItsMessage() async throws {
        let socket = FakeTranscriptionSocket(
            messages: [#"{"message_type":"auth_error","error":"Invalid API key"}"#])
        let transcriber = ElevenLabsSpeechTranscriber(secrets: secrets, connect: { _ in socket })

        let error = await #expect(throws: SpeechTranscriberError.self) {
            _ = try await collect(transcriber.transcribe(audio([Data([1])])))
        }
        #expect(error == .service(kind: "auth_error", message: "Invalid API key"))
        #expect(error?.localizedDescription == "ElevenLabs did not accept the API key. Check it in Settings > Capture.")
    }

    @Test func whenTheLastWordsNeverSettleTranscriptionStillEnds() async throws {
        let socket = FakeTranscriptionSocket(replies: [#"{"message_type":"partial_transcript","text":"call mum"}"#])
        let transcriber = ElevenLabsSpeechTranscriber(
            secrets: secrets, finishTimeout: .milliseconds(50), connect: { _ in socket })

        let updates = try await collect(transcriber.transcribe(audio([Data([1])])))

        #expect(updates == [.partial("call mum")])
        #expect(await socket.isClosed)
    }

    // MARK: - Helpers

    private struct Chunk: Equatable {
        let audio: String
        let commit: Bool
    }

    private func decodeChunk(_ text: String) throws -> Chunk {
        let object = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        #expect(object["message_type"] as? String == "input_audio_chunk")
        #expect(object["sample_rate"] as? Int == 16_000)
        return Chunk(
            audio: try #require(object["audio_base_64"] as? String),
            commit: try #require(object["commit"] as? Bool))
    }

    private func audio(_ chunks: [Data]) -> AsyncThrowingStream<Data, Error> {
        AsyncThrowingStream { continuation in
            for chunk in chunks { continuation.yield(chunk) }
            continuation.finish()
        }
    }

    private func collect(_ stream: AsyncThrowingStream<TranscriptUpdate, Error>) async throws -> [TranscriptUpdate] {
        var updates: [TranscriptUpdate] = []
        for try await update in stream { updates.append(update) }
        return updates
    }
}

/// A WebSocket that answers like the service: `messages` arrive right away, one of `replies`
/// after each audio chunk, and `afterCommit` once a chunk commits the transcript.
actor FakeTranscriptionSocket: TranscriptionSocket {
    private var inbox: [String]
    private var replies: [String]
    private let afterCommit: [String]
    private var waiting: CheckedContinuation<String, Error>?
    private(set) var sent: [String] = []
    private(set) var isClosed = false

    init(messages: [String] = [], replies: [String] = [], afterCommit: [String] = []) {
        self.inbox = messages
        self.replies = replies
        self.afterCommit = afterCommit
    }

    func send(_ text: String) async throws {
        guard !isClosed else { throw URLError(.networkConnectionLost) }
        sent.append(text)
        if !replies.isEmpty { deliver(replies.removeFirst()) }
        if text.contains(#""commit":true"#) { afterCommit.forEach(deliver) }
    }

    func receive() async throws -> String {
        if !inbox.isEmpty { return inbox.removeFirst() }
        guard !isClosed else { throw URLError(.networkConnectionLost) }
        return try await withCheckedThrowingContinuation { waiting = $0 }
    }

    func close() async {
        isClosed = true
        waiting?.resume(throwing: URLError(.networkConnectionLost))
        waiting = nil
    }

    private func deliver(_ message: String) {
        if let waiting {
            self.waiting = nil
            waiting.resume(returning: message)
        } else {
            inbox.append(message)
        }
    }
}
