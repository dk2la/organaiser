import Foundation

/// One operation of the organizer (ADR 0002). The SwiftUI views and the MCP server
/// are thin wrappers that build commands and pass them to `CommandLayer.execute(_:as:)`.
///
/// A command reads and changes `context.state` (and reaches the user's calendars through
/// `context.calendar`) and returns its output or throws a `CommandError`. It never saves or
/// logs itself: the command layer diffs the state,
/// persists the changes and records one Activity log entry for every command that changed something.
/// Commands are `Codable` so they can be logged, sent as MCP tool calls and held by Proposals.
public protocol Command: Codable, Sendable {
    associatedtype Output: Sendable

    /// Stable snake_case name, used as the MCP tool name and in the Activity log, e.g. `create_task`.
    static var name: String { get }

    /// What the command does, for the Agent: the MCP tool description. Every catalog command needs one.
    static var summary: String { get }

    /// A description per argument, keyed by JSON argument name; shown in the MCP tool's input schema.
    /// The schema itself is derived from the command's fields (`ArgumentSchema.arguments(of:)`).
    static var argumentDescriptions: [String: String] { get }

    /// `async` so calendar commands can await the calendar boundary; Tracker commands may stay synchronous.
    func execute(in context: inout CommandContext) async throws(CommandError) -> Output
}

/// A command that only reads. The command layer skips diffing, saving and logging for it.
public protocol Query: Command {}

/// What a command sees while it runs.
public struct CommandContext: Sendable {
    /// The Tracker data; a command changes it in place.
    public internal(set) var state: TrackerState
    /// The current time, from the injected clock; constant during one command.
    public let now: Date
    /// The user's time zone, for resolving days.
    public let timeZone: TimeZone
    /// Who runs the command.
    public let actor: Actor
    /// The user's external calendars (EventKit in the apps, `InMemoryCalendarStore` in tests).
    /// Call `requireCalendarAccess()` before using it.
    public let calendar: any CalendarStore
    /// The Events this command created, changed or deleted, in order. Filled by `saveEvent` and
    /// `deleteEvent`; the command layer records them in the Activity log entry.
    public internal(set) var eventChanges: [EventChange] = []

    /// A fresh identifier for a new record.
    public func newID() -> UUID { UUID() }
}

extension Command {
    public static var summary: String { "" }
    public static var argumentDescriptions: [String: String] { [:] }
}
