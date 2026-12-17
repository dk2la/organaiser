import Foundation

/// One change in the Activity log: who made it, when, with which command,
/// and the record changes needed to undo it.
public struct ActivityEntry: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var time: Date
    public var actor: Actor
    /// The name of the command that made the change, e.g. `create_task`.
    public var commandName: String
    /// The command's arguments as JSON, as it was executed.
    public var arguments: String
    /// Every record the command changed, with its value before and after.
    /// Undo writes the `before` values back.
    public var changes: [RecordChange]

    public init(
        id: UUID,
        time: Date,
        actor: Actor,
        commandName: String,
        arguments: String,
        changes: [RecordChange]
    ) {
        self.id = id
        self.time = time
        self.actor = actor
        self.commandName = commandName
        self.arguments = arguments
        self.changes = changes
    }
}

/// A record before and after a command; `nil` means the record did not exist.
public struct RecordChange: Hashable, Codable, Sendable {
    public var before: TrackerRecord?
    public var after: TrackerRecord?

    public init(before: TrackerRecord?, after: TrackerRecord?) {
        self.before = before
        self.after = after
    }
}
