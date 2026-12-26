#if DEBUG
import Foundation
import OrganaiserCore

/// Dictating in a demo. Nothing is recorded, and nothing is sent anywhere.
enum DemoVoice {
    /// - Parameter problem: `denied`, `offline` or `silent`.
    static func adapters(_ problem: String?) -> (recorder: any AudioRecorder, transcriber: any SpeechTranscriber) {
        (DemoAudioRecorder(isAllowed: problem != "denied"), DemoTranscriber(
            isOffline: problem == "offline", words: problem == "silent" ? [] : DemoTranscriber.words))
    }
}

/// Records silence.
private actor DemoAudioRecorder: AudioRecorder {
    private let recorder: FakeAudioRecorder

    init(isAllowed: Bool) { recorder = FakeAudioRecorder(permission: isAllowed) }

    func requestPermission() async -> Bool { await recorder.requestPermission() }

    func start() async throws -> AsyncThrowingStream<Data, Error> {
        let audio = try await recorder.start()
        await recorder.send(Data(count: 3200))
        return audio
    }

    func stop() async { await recorder.stop() }
}

/// Hears the same words every time, one after another, however quiet it is.
private struct DemoTranscriber: SpeechTranscriber {
    let isOffline: Bool
    let words: [String]

    static let words = """
        Um, call with Anna tomorrow at 15:00, buy, buy coffee, you know, think about how Notes look on the iPhone
        """.split(separator: " ").map(String.init)

    func transcribe(_ audio: AsyncThrowingStream<Data, Error>) -> AsyncThrowingStream<TranscriptUpdate, Error> {
        AsyncThrowingStream { continuation in
            guard !isOffline else {
                return continuation.finish(throwing: SpeechTranscriberError.connectionFailed("There is no network."))
            }
            let speaking = _Concurrency.Task {
                for count in words.indices {
                    try await _Concurrency.Task.sleep(for: .milliseconds(170))
                    continuation.yield(.partial(words[...count].joined(separator: " ")))
                }
            }
            _Concurrency.Task {
                do { for try await _ in audio {} } catch {}  // Until the user ends it.
                speaking.cancel()
                continuation.finish()
            }
        }
    }
}
#endif
