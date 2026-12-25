#if DEBUG
import Foundation
import OrganaiserCore

/// Finds Tasks and Events in a text without a network, by the simple rules of the redesign prototype (its `parse`): a
/// part with a time is an Event, any other is a Task. A dictation is cleaned up as simply.
struct DemoCaptureLLM: CaptureLLM {
    var delay = Duration.zero

    func propose(_ request: ProposalRequest) async throws -> [LLMToolCall] {
        try await _Concurrency.Task.sleep(for: delay)
        let text = Self.withoutFillers(Self.plain(request.transcript))
        if request.tools.contains(where: { $0.name == "write_down" }) { return [try Self.writeDown(text)] }
        return try text
            .split(separator: /[,.;\n]+\s+|\n| и (?=\S+ть\s)| and (?=\S)/)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.count > 3 }
            .map(Self.call)
    }

    /// Without the marks of Markdown.
    private static func plain(_ text: String) -> String {
        text.replacing(/(?m)^\s*(#+|>|[-*] \[[ x]\]|[-*]|\d+\.)\s+/, with: "").replacing(/[`*_]/, with: "")
    }

    private static func withoutFillers(_ text: String) -> String {
        text.replacing(/\b(um+|uh+|you know|ну|короче),?\s+/.ignoresCase(), with: "")
            .replacing(/\b(\w+), (?=\1\b)/, with: "")
    }

    private static func writeDown(_ text: String) throws -> LLMToolCall {
        let clause = String(text.prefix { !",.!?;\n".contains($0) })
        let title = clause.prefix(1).uppercased() + clause.dropFirst()
        let whole = text.prefix(1).uppercased() + text.dropFirst()
        return try call("write_down", ["title": title, "text": whole.hasSuffix(".") ? whole : whole + "."])
    }

    private static func call(for part: String) throws -> LLMToolCall {
        let today = Day(containing: .now, in: .current)
        let day = part.contains(/завтра|tomorrow/.ignoresCase()) ? today.adding(days: 1) : today
        let title = part.replacing(/\s*(завтра|tomorrow|сегодня|today)\s*/.ignoresCase(), with: " ")
            .replacing(/\s*(в|at)?\s*\d{1,2}:\d\d\s*/.ignoresCase(), with: " ")
            .trimmingCharacters(in: .whitespaces)
        var arguments = ["title": title.prefix(1).uppercased() + title.dropFirst()]
        guard let time = part.firstMatch(of: /(\d{1,2}):(\d\d)/) else {
            if day != today { arguments["plannedDate"] = day.description }
            return try call("create_task", arguments)
        }
        arguments["start"] = "\(day)T\(time.1.count == 1 ? "0" : "")\(time.0)"
        return try call("create_event", arguments)
    }

    private static func call(_ name: String, _ arguments: [String: String]) throws -> LLMToolCall {
        LLMToolCall(name: name, arguments: String(data: try JSONEncoder().encode(arguments), encoding: .utf8) ?? "{}")
    }
}

/// The sample data of the redesign prototype, to compare a screen with it.
enum DemoPrototype {
    static let calendars = [
        CalendarInfo(
            id: "work", title: "Work", color: CalendarColor(red: 0.37, green: 0.42, blue: 0.82), isWritable: true),
        CalendarInfo(
            id: "personal", title: "Personal", color: CalendarColor(red: 0.17, green: 0.6, blue: 0.35),
            isWritable: true)
    ]

    static func records(calendar: InMemoryCalendarStore, now: Date = Date()) async throws -> [TrackerRecord] {
        let today = Day(containing: now, in: .current)
        let clock = FixedWallClock(now: time(12, on: today.adding(days: -3)), timeZone: .current)
        let store = InMemoryTrackerStore()
        let commands = CommandLayer(store: store, calendar: calendar, clock: clock)
        func run(_ command: some Command) async throws { _ = try await commands.execute(command, as: .user) }

        try await run(CreateProject(name: "Organaiser", key: "ORG"))
        try await run(CreateProject(name: "Home", key: "HOME"))
        try await run(CreateTask(title: "Show Notes in the command palette", projectKey: "ORG"))
        try await run(CreateTask(title: "Replace the Event form with a panel", projectKey: "ORG"))
        try await run(CreateTask(title: "Order the worktop", projectKey: "HOME"))
        try await run(CreateNote(
            title: "Kitchen measurements", body: "Worktop 240 × 62 cm, window sill at 91 cm.", projectKey: "HOME"))
        clock.advance(by: 2 * 24 * 3600)
        try await run(CreateNote(
            title: "Идеи на январь", body: "- Поездка в горы на выходные\n- Разобрать старые фотографии"))
        clock.advance(by: min(time(16, on: today).addingTimeInterval(4 * 60), now).timeIntervalSince(clock.now))
        try await run(CreateNote(title: "How notes should feel", body: """
            Open the page and write. No title field, no Save.

            ## What annoys me

            - [x] Six steps to write one line
            - [ ] Losing the cursor after Save
            - [ ] A form for something that is just text

            > The first line is the title. That is the whole rule.

            Try it here: type `#`, `-`, `[]` or `/` at the start of a line.
            """, projectKey: "ORG"))
        return try await store.load()
    }

    private static func time(_ hour: Int, on day: Day) -> Date {
        day.start(in: .current).addingTimeInterval(Double(hour) * 3600)
    }
}
#endif
