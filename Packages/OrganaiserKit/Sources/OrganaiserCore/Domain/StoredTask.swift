import Foundation

/// What a `Task` holds; see there what each field means. Its names are those in the stored JSON.
struct StoredTask: Hashable, Codable, Sendable {
    let id: UUID
    var key: TaskKey
    var title: String
    var statusID: Status.ID
    var createdAt: Date
    var doneAt: Date?
    var canceledAt: Date?
    var projectID: Project.ID?
    var description: String?
    var priority: Priority?
    var deadline: Day?
    var plannedDate: Day?
    var labelIDs: [TaskLabel.ID]?
    var epicID: Epic.ID?
    var milestoneID: Milestone.ID?
    var estimate: Int?
    var sprintID: Sprint.ID?
    var aliases: [TaskKey]?
    var checklist: [ChecklistItem]?
    var eventLinks: [EventLink]?
    var deletedAt: Date?
    var deletedWithProject: Bool?
    var noteID: Note.ID?
    var manualOrder: String?
    var agent: String?
    var parentID: Task.ID?
    var deletedWithTask: Task.ID?
}

extension Task {
    /// The fields of a Task and all copies of it.
    final class Box: Sendable {
        let fields: StoredTask

        init(_ fields: StoredTask) { self.fields = fields }
    }

    public init(from decoder: any Decoder) throws {
        self.init(try StoredTask(from: decoder))
    }

    public func encode(to encoder: any Encoder) throws {
        try box.fields.encode(to: encoder)
    }

    public static func == (lhs: Task, rhs: Task) -> Bool {
        lhs.box === rhs.box || lhs.box.fields == rhs.box.fields
    }

    public func hash(into hasher: inout Hasher) { hasher.combine(box.fields) }
}
