import Foundation

/// The link from an Event back to the Task it was scheduled for: `organaiser://task/<Task id>`.
/// Scheduling stores it in the Event's URL and notes, both of which EventKit (and the calendar
/// server) keep, so another calendar app shows it and opening it opens the Task in Organaiser.
/// It uses the Task id, not the Task key, because a Task key can change.
public enum TaskLink {
    /// The URL scheme the apps register to open Tasks.
    public static let scheme = "organaiser"
    private static let host = "task"

    /// The link to the Task with `taskID`.
    public static func url(for taskID: Task.ID) -> URL {
        // A fixed scheme and host plus a UUID always form a valid URL.
        // swiftlint:disable:next force_unwrapping
        URL(string: "\(scheme)://\(host)/\(taskID.uuidString)")!
    }

    /// The Task id in a Task link, or nil when `url` is not one.
    public static func taskID(in url: URL) -> Task.ID? {
        guard url.scheme?.lowercased() == scheme, url.host()?.lowercased() == host else { return nil }
        return UUID(uuidString: url.lastPathComponent)
    }

    /// The Task id of the first Task link in `text` (e.g. an Event's notes), or nil when there is none.
    public static func taskID(inText text: String) -> Task.ID? {
        let prefix = "\(scheme)://\(host)/"
        guard let range = text.range(of: prefix, options: .caseInsensitive) else { return nil }
        let idText = text[range.upperBound...].prefix(36)
        return UUID(uuidString: String(idText))
    }

    /// The line scheduling adds to the notes of an Event made for the Task `key`.
    static func notesLine(for task: Task) -> String {
        "Scheduled for Task \(task.key) in Organaiser: \(url(for: task.id).absoluteString)"
    }
}

extension Event {
    /// The id of the Task this Event was scheduled for, from its URL or, when a calendar dropped the URL,
    /// its notes; nil for an Event not made by scheduling a Task.
    public var linkedTaskID: Task.ID? {
        if let url, let id = TaskLink.taskID(in: url) { return id }
        return notes.flatMap(TaskLink.taskID(inText:))
    }
}

/// A Task's link to an Event made by scheduling it. The Task keeps the Event's identifiers to find it
/// again, and its title and times as scheduled, to name it once the Event is gone. After scheduling the
/// two are independent: changing the Event does not change the link, and the other way round.
public struct EventLink: Hashable, Codable, Sendable {
    /// The Event's identifier on the calendar server (`Event.externalID`), the same on every device.
    public var externalID: String?
    /// The Event's identifier on the device that scheduled it (`EventRef.eventID`): used when the
    /// calendar gave no external identifier.
    public var eventID: String
    /// The Event's title when it was scheduled.
    public var title: String
    /// When the Event started and ended when it was scheduled.
    public var start: Date
    public var end: Date

    public init(externalID: String?, eventID: String, title: String, start: Date, end: Date) {
        self.externalID = externalID
        self.eventID = eventID
        self.title = title
        self.start = start
        self.end = end
    }

    /// The link to `event` as it is now.
    public init(to event: Event) {
        self.init(
            externalID: event.externalID, eventID: event.ref.eventID, title: event.title, start: event.start,
            end: event.end
        )
    }
}
