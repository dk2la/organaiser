import Foundation

/// The Events a Task was scheduled in, as the calendar has them now. An Event that no longer exists is a
/// dead link (`event` nil), not an error.
public struct ListTaskEvents: Query {
    public static let name = "list_task_events"
    public static let summary = """
        List the Events made by scheduling a Task (schedule_task), oldest first, as the calendar has them now. \
        An Event deleted since is returned with event null and the title and times it had when it was scheduled.
        """
    public static let argumentDescriptions = ["task": "The Task key (e.g. T-3) or the Task id."]

    public var task: String

    public init(task: String) {
        self.task = task
    }

    public func execute(in context: inout CommandContext) async throws(CommandError) -> [LinkedEvent] {
        let links = try context.state.task(referencedBy: task).eventLinks ?? []
        guard !links.isEmpty else { return [] }
        try await context.requireCalendarAccess()
        var result: [LinkedEvent] = []
        for link in links {
            result.append(LinkedEvent(link: link, event: try await context.event(linkedBy: link)))
        }
        return result
    }
}

/// A Task's link to an Event and the Event it leads to; `event` is nil when the Event was deleted.
public struct LinkedEvent: Hashable, Codable, Sendable {
    public var link: EventLink
    public var event: Event?

    public init(link: EventLink, event: Event?) {
        self.link = link
        self.event = event
    }
}

extension CommandContext {
    /// The Event `link` leads to on this device: found by its external identifier (the same on every device),
    /// else by the identifier of the device that scheduled it; nil when it no longer exists.
    func event(linkedBy link: EventLink) async throws(CommandError) -> Event? {
        do {
            if let externalID = link.externalID, let found = try await calendar.event(externalID: externalID) {
                return found
            }
            return try await calendar.event(EventRef(eventID: link.eventID))
        } catch {
            throw .calendarFailed(error.localizedDescription)
        }
    }
}
