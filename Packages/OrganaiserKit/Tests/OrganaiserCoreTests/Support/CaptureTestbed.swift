import Foundation
import OrganaiserCore

/// A Capture service over a fake LLM, in-memory stores and a fixed clock
/// (Thursday 17 December 2026, 14:30 in Moscow): one device with its command layer and Capture pipeline.
struct CaptureTestbed {
    static let now = Date(timeIntervalSince1970: 1_797_507_000)

    let store: InMemoryTrackerStore
    let calendar: InMemoryCalendarStore
    let commands: CommandLayer
    let llm: FakeCaptureLLM
    let audio: InMemoryCaptureAudioStore
    let transcriber: SwitchableTranscriber
    let clock: FixedWallClock
    let modelID: String
    let service: CaptureService

    init(
        llm: FakeCaptureLLM,
        transcriber: FakeSpeechTranscriber = FakeSpeechTranscriber(),
        store: InMemoryTrackerStore = InMemoryTrackerStore(),
        calendar: InMemoryCalendarStore = InMemoryCalendarStore(),
        audio: InMemoryCaptureAudioStore = InMemoryCaptureAudioStore(),
        modelID: String = "anthropic/claude-haiku-5.5",
        timeZone: TimeZone = testTimeZone
    ) {
        self.init(
            llm: llm, transcriber: SwitchableTranscriber(transcriber), store: store, calendar: calendar,
            audio: audio, modelID: modelID, clock: FixedWallClock(now: CaptureTestbed.now, timeZone: timeZone))
    }

    private init(
        llm: FakeCaptureLLM, transcriber: SwitchableTranscriber, store: InMemoryTrackerStore,
        calendar: InMemoryCalendarStore, audio: InMemoryCaptureAudioStore, modelID: String, clock: FixedWallClock
    ) {
        self.store = store
        self.calendar = calendar
        self.clock = clock
        self.llm = llm
        self.audio = audio
        self.transcriber = transcriber
        self.modelID = modelID
        let pipeline = CapturePipeline(
            llm: llm,
            preferences: InMemoryCapturePreferencesStore(CapturePreferences(llmModelID: modelID)),
            transcriber: transcriber,
            audio: audio)
        commands = CommandLayer(store: store, calendar: calendar, clock: clock, capture: pipeline)
        service = CaptureService(commands: commands)
    }

    /// The same device after the app restarted: a new command layer and service over the same stores.
    func restarted(llm: FakeCaptureLLM? = nil) -> CaptureTestbed {
        CaptureTestbed(
            llm: llm ?? self.llm, transcriber: transcriber, store: store, calendar: calendar, audio: audio,
            modelID: modelID, clock: clock)
    }

    /// The titles of all Tasks on the board.
    func taskTitles() async throws -> [String] {
        try await commands.execute(ListTasks(.board()), as: .user).groups.flatMap(\.tasks).map(\.title)
    }
}

extension LLMToolCall {
    /// A call of the tool `name` with these JSON arguments, as the LLM would send it.
    static func call(_ name: String, _ arguments: [String: Any]) -> LLMToolCall {
        let data = (try? JSONSerialization.data(withJSONObject: arguments, options: .sortedKeys)) ?? Data()
        return LLMToolCall(name: name, arguments: String(bytes: data, encoding: .utf8) ?? "{}")
    }

    /// A `create_task` call as the LLM would send it.
    static func createTask(title: String, projectKey: String? = nil) -> LLMToolCall {
        var arguments: [String: String] = ["title": title]
        arguments["projectKey"] = projectKey
        let data = (try? JSONSerialization.data(withJSONObject: arguments, options: .sortedKeys)) ?? Data()
        return LLMToolCall(name: "create_task", arguments: String(bytes: data, encoding: .utf8) ?? "{}")
    }
}

/// A speech transcriber whose behaviour a test can change, e.g. offline first and online later.
final class SwitchableTranscriber: SpeechTranscriber, @unchecked Sendable {
    private let lock = NSLock()
    private var current: FakeSpeechTranscriber

    init(_ transcriber: FakeSpeechTranscriber) {
        current = transcriber
    }

    /// From now on, transcribes with `transcriber`.
    func use(_ transcriber: FakeSpeechTranscriber) {
        lock.withLock { current = transcriber }
    }

    func transcribe(_ audio: AsyncThrowingStream<Data, Error>) -> AsyncThrowingStream<TranscriptUpdate, Error> {
        lock.withLock { current }.transcribe(audio)
    }
}

extension FakeSpeechTranscriber {
    /// A transcriber that cannot reach the service, as when the device is offline.
    static var offline: FakeSpeechTranscriber {
        FakeSpeechTranscriber(failure: .connectionFailed("The Internet connection appears to be offline."))
    }

    /// A transcriber that hears `text` once the audio ends.
    static func hearing(_ text: String) -> FakeSpeechTranscriber {
        FakeSpeechTranscriber(final: [.committed(text)])
    }
}
