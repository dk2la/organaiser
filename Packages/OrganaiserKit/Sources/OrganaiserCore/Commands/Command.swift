import Foundation

/// One operation of the organizer. The SwiftUI views and the MCP server
/// are thin wrappers that build commands and pass them to `CommandLayer.execute(_:as:)`.
///
/// A command reads and changes `context.state` (and reaches the user's calendars through
/// `context.calendar`) and returns its output or throws a `CommandError`. It never saves or
/// logs itself: the command layer diffs the state,
/// persists the changes and records one Activity log entry for every command that changed something, or goes on with
/// an earlier one (`CommandContext.continuedEntry`).
/// Commands are `Codable` so they can be logged, sent as MCP tool calls and held by Proposals.
public protocol Command: Codable, Sendable, ArgumentsDescribing {
    associatedtype Output: Sendable

    /// Stable snake_case name, used as the MCP tool name and in the Activity log, e.g. `create_task`.
    static var name: String { get }

    /// What the command does, for the Agent: the MCP tool description. Every catalog command needs one.
    static var summary: String { get }

    /// A description per argument, keyed by JSON argument name; shown in the MCP tool's input schema.
    /// The schema itself is derived from the command's fields (`ArgumentSchema.arguments(of:)`).
    static var argumentDescriptions: [String: String] { get }

    /// The rule whose work the command does, whoever asked for it: its changes are then recorded as automatic. nil for
    /// every command that does what its Actor wants.
    static var automaticRule: AutomaticRule? { get }

    /// `async` so calendar commands can await the calendar boundary; Tracker commands may stay synchronous.
    func execute(in context: inout CommandContext) async throws(CommandError) -> Output
}

/// A command that only reads. The command layer skips diffing, saving and logging for it.
public protocol Query: Command {}

/// What a command sees while it runs.
public struct CommandContext: Sendable {
    /// The Tracker data; a command changes it in place.
    public internal(set) var state: TrackerState {
        didSet { derived = nil }
    }
    /// The current time, from the injected clock; constant during one command.
    public let now: Date
    /// The user's time zone, for resolving days.
    public let timeZone: TimeZone
    /// The day the user's weeks start on: 1 = Sunday, 2 = Monday, …
    public let firstWeekday: Int
    /// How the user writes dates.
    public let locale: Locale
    /// Who runs the command.
    public let actor: Actor
    /// The user's external calendars (EventKit in the apps, `InMemoryCalendarStore` in tests).
    /// Call `requireCalendarAccess()` before using it.
    public let calendar: any CalendarStore
    /// The sprints, once a command asked for them (see `sprints()`).
    var sprintIndex: SprintIndex?
    /// What earlier queries worked out from the same data; nil once that was changed.
    var derived: DerivedData?
    /// The Tasks for which the command was asked for a sprint, or for none: no rule changes that.
    var settledSprints: Set<Task.ID> = []
    /// The user's changes on this device that can still be undone, oldest first; only `UndoLastChange` uses it.
    var ownChanges: [ActivityEntry.ID] = []
    /// The Events this command created, changed or deleted, in order. Filled by `saveEvent` and
    /// `deleteEvent`; the command layer records them in the Activity log entry.
    public internal(set) var eventChanges: [EventChange] = []

    /// The id of the Activity log entry, for a command that must not be logged twice when two devices run it at the
    /// same moment; nil for a new one.
    var entryID: UUID?
    /// The Activity log entry this command goes on with instead of adding one, such as that of a stretch of writing;
    /// nil for a new one. It then tells what both did, and is gone when nothing is left of that.
    var continuedEntry: ActivityEntry?

    /// The sprints of all Projects now, worked out once per command. Set `sprintIndex` to nil after changing a plan.
    mutating func sprints() -> SprintIndex {
        if let sprintIndex { return sprintIndex }
        let index = derived?.sprints(of: state, at: now) ?? SprintIndex(state, now: now)
        sprintIndex = index
        return index
    }

    var searchTexts: SearchTexts { derived?.searchTexts ?? SearchTexts() }

    /// A fresh identifier for a new record.
    public func newID() -> UUID { UUID() }
}

extension Command {
    public static var summary: String { "" }
    public static var argumentDescriptions: [String: String] { [:] }
    public static var automaticRule: AutomaticRule? { nil }
}

/// A command with slow work, such as an LLM call or transcribing audio, that must not hold up other
/// commands. The command layer first runs `prepared(in:)` outside its one-at-a-time section, on a snapshot
/// of the data, then runs `execute(in:)` of the returned command as usual. `execute` must check again
/// what it relies on: other commands may have changed the data meanwhile.
public protocol PreparedCommand: Command {
    /// The command with the results of the slow work, ready to run.
    func prepared(in context: PreparationContext) async throws(CommandError) -> Self
}

/// What a command sees while it prepares: the data as it was when preparing started, and the services
/// for slow work.
public struct PreparationContext: Sendable {
    /// The Tracker data when preparing started; read only.
    public let state: TrackerState
    public let now: Date
    public let timeZone: TimeZone
    public let actor: Actor
    /// The Capture pipeline (LLM, speech recognition, queued audio); nil when the app has none.
    let capture: CapturePipeline?
    /// Reads GitHub; nil on a device that does not.
    let gitHub: GitHubReader?
    /// Whether the app may change data by a rule now (see `TrackerStore`).
    let canRunAutomaticRules: Bool

    /// The Capture pipeline, or an error saying Capture is not set up.
    func requireCapture() throws(CommandError) -> CapturePipeline {
        guard let capture else { throw .capture(.notSetUp) }
        return capture
    }
}
