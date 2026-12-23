import Foundation
import OrganaiserCore

/// Tracker data as the version before Status categories stored it: a Status has a role or none.
/// Written as JSON, because this version cannot write it any more.
enum OldTrackerData {
    static let backlog = status(1, "Backlog", position: 0, role: "backlog")
    static let toDo = status(2, "To Do", position: 1)
    static let inProgress = status(3, "In Progress", position: 2)
    static let onHold = status(4, "On Hold", position: 3)
    static let done = status(5, "Done", position: 4, role: "done")
    static let statuses = [backlog, toDo, inProgress, onHold, done]

    /// The JSON of the Status with the fixed id `number`.
    static func status(_ number: Int, _ name: String, position: Int, role: String? = nil) -> String {
        let role = role.map { #","role":"\#($0)""# } ?? ""
        return #"{"id":"\#(id(number))","name":"\#(name)","position":\#(position)\#(role)}"#
    }

    static func id(_ number: Int) -> UUID {
        // swiftlint:disable:next force_unwrapping
        UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", number))!
    }

    static func records(_ statuses: [String] = statuses) throws -> [TrackerRecord] {
        try statuses.map { try JSONDecoder().decode(TrackerRecord.self, from: Data(#"{"status":{"_0":\#($0)}}"#.utf8)) }
    }

    /// An Activity log entry whose changes hold old Statuses, each as its JSON before and after.
    static func entry(_ commandName: String, _ changes: [(before: String?, after: String?)]) throws -> ActivityEntry {
        let json = changes.map { change in
            let sides = [("before", change.before), ("after", change.after)].compactMap { name, status in
                status.map { #""\#(name)":{"status":{"_0":\#($0)}}"# }
            }
            return "{\(sides.joined(separator: ","))}"
        }
        let entry = """
            {"id":"\(UUID())","time":0,"actor":{"user":{}},"commandName":"\(commandName)","arguments":"{}",
            "changes":[\(json.joined(separator: ","))]}
            """
        return try JSONDecoder().decode(ActivityEntry.self, from: Data(entry.utf8))
    }

    static func task(
        _ number: Int, _ title: String, in status: Int, doneAt: Date? = nil, project: Project? = nil
    ) -> Task {
        Task(id: UUID(), key: TaskKey(prefix: project?.key ?? "T", number: number), title: title, statusID: id(status),
             createdAt: Date(timeIntervalSinceReferenceDate: Double(number)), doneAt: doneAt, projectID: project?.id)
    }

    static func project(_ name: String, _ key: String) -> Project {
        Project(id: UUID(), name: name, key: key, createdAt: Date(timeIntervalSinceReferenceDate: 0))
    }

    /// An Activity log entry for changes of records whose form did not change.
    static func entry(_ commandName: String, _ changes: [RecordChange]) -> ActivityEntry {
        ActivityEntry(
            id: UUID(), time: Date(timeIntervalSinceReferenceDate: 0), actor: .user, commandName: commandName,
            arguments: "{}", changes: changes)
    }
}
