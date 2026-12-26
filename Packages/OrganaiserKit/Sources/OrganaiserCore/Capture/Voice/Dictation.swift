import Foundation
import Observation

/// Speech that is being written down: it reads the microphone, keeps the audio, and shows the words the speech
/// recognition service makes of it while the user speaks. When the service cannot be reached the recording goes on,
/// and the audio is what is left to transcribe later.
@MainActor
@Observable
public final class Dictation {
    /// What a finished recording left.
    public enum Outcome: Hashable, Sendable {
        case heard(String)
        /// There is no network: the audio waits to be transcribed.
        case offline(Data)
        case nothing
    }

    private let recorder: (any AudioRecorder)?
    private let transcriber: (any SpeechTranscriber)?
    /// Takes over what the service hears.
    @ObservationIgnored private var recording: _Concurrency.Task<Void, Never>?
    /// Reads the microphone, keeps the audio and passes it on to the transcriber.
    @ObservationIgnored private var listening: _Concurrency.Task<Void, Never>?
    @ObservationIgnored private var audio = Data()
    /// Told when a recording broke off. The words heard until then stay in `transcript`.
    @ObservationIgnored var onFailure: @MainActor (any Error) -> Void = { _ in }

    /// True from `start()` until the recording stops or fails.
    public private(set) var isRecording = false
    /// True after `stop()` while the service settles the last words.
    public private(set) var isFinishing = false
    /// What the user said in the recording that runs or ended last.
    public private(set) var transcript = LiveTranscript()
    /// Whether the service could not be reached during this recording.
    public private(set) var isOffline = false
    /// What the last recording left, once it is finished.
    @ObservationIgnored private(set) var outcome: Outcome?
    /// Whether the user turned microphone access off.
    public private(set) var isMicrophoneDenied = false

    /// - Parameters:
    ///   - recorder, transcriber: without them it cannot record.
    public init(recorder: (any AudioRecorder)?, transcriber: (any SpeechTranscriber)?) {
        self.recorder = recorder
        self.transcriber = transcriber
    }

    public var canRecord: Bool { recorder != nil && transcriber != nil }

    /// Asks for the microphone, then records and transcribes until `stop()`. Returns why it could not start.
    func start() async -> DictationError? {
        guard let recorder, let transcriber, !isRecording, recording == nil else { return nil }
        guard await recorder.requestPermission() else {
            isMicrophoneDenied = true
            return .microphoneDenied
        }
        isMicrophoneDenied = false
        let heard: AsyncThrowingStream<Data, Error>
        do {
            heard = try await recorder.start()
        } catch {
            return .couldNotStart(error.localizedDescription)
        }
        transcript = LiveTranscript()
        audio = Data()
        outcome = nil
        isOffline = false
        isRecording = true
        transcribe(heard, from: recorder, with: transcriber)
        return nil
    }

    private func transcribe(
        _ recorded: AsyncThrowingStream<Data, Error>, from recorder: any AudioRecorder,
        with transcriber: any SpeechTranscriber
    ) {
        let (heard, feed) = AsyncThrowingStream<Data, Error>.makeStream()
        listening = _Concurrency.Task { [weak self] in
            do {
                for try await chunk in recorded {
                    self?.audio.append(chunk)
                    feed.yield(chunk)
                }
                feed.finish()
            } catch {
                feed.finish(throwing: error)
            }
        }
        let updates = transcriber.transcribe(heard)
        recording = _Concurrency.Task { [weak self] in
            do {
                for try await update in updates {
                    self?.transcript.apply(update)
                }
            } catch SpeechTranscriberError.connectionFailed {
                // No network: keep recording; the audio is transcribed later.
                self?.isOffline = true
            } catch {
                await recorder.stop()
                self?.fail(error)
            }
        }
    }

    /// Stops the microphone, waits for the last words and returns what was said; nil when nothing was being recorded,
    /// or when it broke off meanwhile, which `onFailure` told.
    func stop() async -> Outcome? {
        guard isRecording, let recorder, let recording else { return nil }
        isFinishing = true
        await recorder.stop()
        await recording.value
        await listening?.value
        isFinishing = false
        guard isRecording else { return nil }
        isRecording = false
        let (audio, isOffline) = (audio, isOffline)
        reset()
        let result: Outcome = if isOffline {
            audio.isEmpty ? .nothing : .offline(audio)
        } else {
            transcript.isEmpty ? .nothing : .heard(transcript.text)
        }
        outcome = result
        return result
    }

    private func fail(_ error: any Error) {
        isRecording = false
        reset()
        onFailure(error)
    }

    private func reset() {
        isOffline = false
        recording = nil
        listening = nil
        audio = Data()
    }
}

/// Why a dictation did not start, for the user.
enum DictationError: Error, Hashable, LocalizedError {
    case microphoneDenied
    case couldNotStart(String)

    var errorDescription: String? {
        switch self {
        case .microphoneDenied:
            "Organaiser may not use the microphone. Allow it in the system's Privacy settings, then try again."
        case .couldNotStart(let reason): "Could not start recording: \(reason)"
        }
    }
}
