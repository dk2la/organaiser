import Foundation
import OrganaiserCore

/// A Capture service over a fake LLM, in-memory stores and a fixed clock
/// (Thursday 17 December 2026, 14:30 in Moscow).
struct CaptureTestbed {
    static let now = Date(timeIntervalSince1970: 1_797_507_000)

    let commands: CommandLayer
    let store: InMemoryCaptureStore
    let llm: FakeCaptureLLM
    let service: CaptureService

    init(
        llm: FakeCaptureLLM,
        commands: CommandLayer = makeCommandLayer(now: CaptureTestbed.now),
        store: InMemoryCaptureStore = InMemoryCaptureStore(),
        modelID: String = "anthropic/claude-haiku-5.5",
        timeZone: TimeZone = testTimeZone
    ) {
        self.commands = commands
        self.store = store
        self.llm = llm
        service = CaptureService(
            commands: commands,
            llm: llm,
            store: store,
            preferences: InMemoryCapturePreferencesStore(CapturePreferences(llmModelID: modelID)),
            clock: FixedWallClock(now: CaptureTestbed.now, timeZone: timeZone)
        )
    }

    /// The titles of all Tasks on the board.
    func taskTitles() async throws -> [String] {
        try await commands.execute(ListBoard(), as: .user).columns.flatMap(\.tasks).map(\.title)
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
