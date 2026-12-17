import Foundation

/// Removes a Task's link to an Event, e.g. a dead link to an Event deleted in the calendar.
/// The Event itself is not touched.
public struct RemoveEventLink: Command {
    public static let name = "remove_event_link"
    public static let summary = """
        Remove a Task's link to an Event made by schedule_task, e.g. a dead link to an Event that was deleted \
        (list_task_events returns it with event null). The Event itself is left as it is.
        """
    public static let argumentDescriptions = [
        "task": "The Task key (e.g. T-3) or the Task id.",
        "eventID": "The link's eventID, as list_task_events returns it in link.eventID."
    ]

    public var task: String
    public var eventID: String

    public init(task: String, eventID: String) {
        self.task = task
        self.eventID = eventID
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Task {
        var linked = try context.state.task(referencedBy: task)
        var links = linked.eventLinks ?? []
        guard let index = links.firstIndex(where: { $0.eventID == eventID }) else {
            throw .notFound("The Event link")
        }
        links.remove(at: index)
        linked.eventLinks = links.isEmpty ? nil : links
        context.state.tasks[linked.id] = linked
        return linked
    }
}
