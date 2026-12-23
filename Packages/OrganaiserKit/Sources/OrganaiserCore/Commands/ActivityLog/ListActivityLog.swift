/// The Activity log, newest first, optionally only the changes of one kind of Actor.
public struct ListActivityLog: Query {
    public static let name = "list_activity_log"
    public static let summary = """
        List the Activity log, newest first: every change with its Actor (the user, an Agent or an automatic rule), \
        time, command and changed records. Use an entry's id with undo_change.
        """
    public static let argumentDescriptions = [
        "actor": "Only the changes of this kind of Actor; omit to list every change."
    ]

    /// Which Actor's changes to list; `nil` lists every change.
    public var actor: ActorFilter?

    public init(actor: ActorFilter? = nil) {
        self.actor = actor
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> [ActivityEntry] {
        context.state.activityLog.reversed().filter { entry in
            actor?.matches(entry.actor) ?? true
        }
    }
}

/// Selects Activity log entries by who made them.
public enum ActorFilter: String, Hashable, Codable, Sendable, CaseIterable, Identifiable, ArgumentSchemaProviding {
    /// Changes by the user (including confirmed Proposals).
    case user
    /// Changes by any Agent.
    case agent
    /// Changes the app made by a rule, e.g. the sprint rollover.
    case automatic

    public var id: String { rawValue }

    public func matches(_ actor: Actor) -> Bool {
        switch (self, actor) {
        case (.user, .user), (.agent, .agent), (.automatic, .automatic): true
        default: false
        }
    }
}
