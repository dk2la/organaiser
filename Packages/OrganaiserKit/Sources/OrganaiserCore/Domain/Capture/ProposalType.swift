import Foundation

/// The type of a Proposal, one per `ProposedCommand` case. The user can change a Proposal's type
/// to fix a misread (e.g. a Task instead of an Event).
public enum ProposalType: String, CaseIterable, Hashable, Codable, Sendable {
    case task
    case event
    case note
    case deadline
    case plannedDate
    case project

    /// The type as shown on a card, e.g. "Planned date".
    public var name: String {
        switch self {
        case .task: "Task"
        case .event: "Event"
        case .note: "Note"
        case .deadline: "Deadline"
        case .plannedDate: "Planned date"
        case .project: "Project"
        }
    }

    /// The name after "a" or "an", e.g. "an Event".
    public var nameWithArticle: String {
        self == .event ? "an Event" : "a \(name)"
    }
}

extension ProposedCommand {
    /// The Proposal's type.
    public var type: ProposalType {
        switch self {
        case .createTask: .task
        case .createEvent: .event
        case .createNote: .note
        case .setTaskDeadline: .deadline
        case .setTaskPlannedDate: .plannedDate
        case .createProject: .project
        }
    }

    /// The types this Proposal can change to, its own first excluded, in `ProposalType` order.
    /// A new item (Task, Event, Note, Project) can become a Task, an Event or a Note; the Deadline
    /// and the Planned date of an existing Task can swap. A Project needs a Project key, so nothing
    /// else becomes one.
    public var otherTypes: [ProposalType] {
        let fields = SharedFields(self, timeZone: .gmt)
        return ProposalType.allCases.filter { $0 != type && fields.canMake($0) }
    }

    /// The same Proposal as another type: the shared fields (title, day, Project, notes, the Task)
    /// carry over and the rest is dropped. Nil when the fields needed by `type` are missing.
    /// - Parameters:
    ///   - today: the day an Event lands on when the Proposal has no day.
    ///   - timeZone: the user's time zone, for Event days.
    public func changingType(to type: ProposalType, today: Day, timeZone: TimeZone) -> ProposedCommand? {
        guard type != self.type else { return self }
        let fields = SharedFields(self, timeZone: timeZone)
        guard fields.canMake(type) else { return nil }
        switch type {
        case .task:
            let title = fields.title ?? ""
            return .createTask(CreateTask(title: title, projectKey: fields.projectKey, plannedDate: fields.day))
        case .event:
            let title = fields.title ?? ""
            let day = fields.day ?? today
            return .createEvent(CreateEvent(
                calendarID: nil, title: title,
                start: day.start(in: timeZone), end: day.adding(days: 1).start(in: timeZone),
                isAllDay: true, notes: fields.notes))
        case .note:
            let title = fields.title ?? ""
            return .createNote(CreateNote(title: title, body: fields.notes, projectKey: fields.projectKey))
        case .deadline:
            let task = fields.task ?? ""
            return .setTaskDeadline(SetTaskDeadline(task: task, deadline: fields.day))
        case .plannedDate:
            let task = fields.task ?? ""
            return .setTaskPlannedDate(SetTaskPlannedDate(task: task, plannedDate: fields.day))
        case .project:
            return nil
        }
    }
}

/// The fields Proposal types have in common, read from one command.
private struct SharedFields {
    /// The title of the new item (a Project's name); nil for changes to an existing Task.
    var title: String?
    /// The item's day: a Task's Planned date (else its Deadline), the day an Event starts, the day
    /// of a Deadline or Planned date.
    var day: Day?
    var projectKey: String?
    /// An Event's notes or a Note's text.
    var notes: String?
    /// The existing Task a Deadline or Planned date is for.
    var task: String?

    init(_ command: ProposedCommand, timeZone: TimeZone) {
        switch command {
        case .createTask(let command):
            title = command.title
            day = command.plannedDate ?? command.deadline
            projectKey = command.projectKey
        case .createEvent(let command):
            title = command.title
            day = Day(containing: command.start, in: timeZone)
            notes = command.notes
        case .createNote(let command):
            title = command.title
            projectKey = command.projectKey
            notes = command.body
        case .setTaskDeadline(let command):
            task = command.task
            day = command.deadline
        case .setTaskPlannedDate(let command):
            task = command.task
            day = command.plannedDate
        case .createProject(let command):
            title = command.name
        }
    }

    /// True when these fields are enough for a Proposal of `type` (a Project needs a Project key).
    func canMake(_ type: ProposalType) -> Bool {
        switch type {
        case .task, .event, .note: title != nil
        case .deadline, .plannedDate: task != nil
        case .project: false
        }
    }
}
