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
    /// Every Event the command created, changed or deleted in the external calendar, in order.
    /// Undo writes the `before` values back through the calendar boundary.
    public var eventChanges: [EventChange]
    /// The Tasks that changed records belong to, such as the Task of a Comment, with their key at that time;
    /// nil when there are none. Those that changed themselves are in `changes`.
    public var relatedTasks: [RelatedTask]?

    public init(
        id: UUID,
        time: Date,
        actor: Actor,
        commandName: String,
        arguments: String,
        changes: [RecordChange],
        eventChanges: [EventChange] = [],
        relatedTasks: [RelatedTask]? = nil
    ) {
        self.id = id
        self.time = time
        self.actor = actor
        self.commandName = commandName
        self.arguments = arguments
        self.changes = changes
        self.eventChanges = eventChanges
        self.relatedTasks = relatedTasks
    }

    private enum CodingKeys: String, CodingKey {
        case id, time, actor, commandName, arguments, changes, eventChanges, relatedTasks
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        time = try container.decode(Date.self, forKey: .time)
        actor = try container.decode(Actor.self, forKey: .actor)
        commandName = try container.decode(String.self, forKey: .commandName)
        arguments = try container.decode(String.self, forKey: .arguments)
        changes = try container.decode([RecordChange].self, forKey: .changes)
        // Entries saved before Events were logged have no event changes.
        eventChanges = try container.decodeIfPresent([EventChange].self, forKey: .eventChanges) ?? []
        relatedTasks = try container.decodeIfPresent([RelatedTask].self, forKey: .relatedTasks)
    }
}

/// How an Activity log entry names a Task that did not change itself.
public struct RelatedTask: Identifiable, Hashable, Codable, Sendable {
    public let id: Task.ID
    public var key: TaskKey

    public init(id: Task.ID, key: TaskKey) {
        self.id = id
        self.key = key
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

extension [RecordChange] {
    /// These changes and the `later` ones as one: each record from before the first to after the last. A record that is
    /// back to what it was is left out.
    func continued(by later: [RecordChange]) -> [RecordChange] {
        var changes = self
        for change in later {
            let id = (change.after ?? change.before)?.id
            if let index = changes.firstIndex(where: { ($0.after ?? $0.before)?.id == id }) {
                changes[index].after = change.after
            } else {
                changes.append(change)
            }
        }
        return changes.filter { $0.before != $0.after }
    }
}

/// An Event before and after a command; `nil` means it did not exist (created) or no longer exists
/// (deleted). Events live in the external calendar, so undo writes `before` back through the
/// calendar boundary.
public struct EventChange: Hashable, Codable, Sendable {
    public var before: Event?
    public var after: Event?
    /// Which occurrences of a recurring Event the change applied to.
    public var span: RecurrenceSpan

    public init(before: Event?, after: Event?, span: RecurrenceSpan = .thisOccurrence) {
        self.before = before
        self.after = after
        self.span = span
    }
}
