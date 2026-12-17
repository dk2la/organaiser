/// The Activity log, newest first, optionally only the changes of one kind of Actor.
public struct ListActivityLog: Query {
    public static let name = "list_activity_log"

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
public enum ActorFilter: String, Hashable, Codable, Sendable, CaseIterable, Identifiable {
    /// Changes by the user (including confirmed Proposals).
    case user
    /// Changes by any Agent.
    case agent

    public var id: String { rawValue }

    public func matches(_ actor: Actor) -> Bool {
        switch (self, actor) {
        case (.user, .user), (.agent, .agent): true
        default: false
        }
    }
}
