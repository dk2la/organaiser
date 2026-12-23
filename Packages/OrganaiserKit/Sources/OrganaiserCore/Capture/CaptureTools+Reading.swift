import Foundation

/// Reading the LLM's answer: tool calls become Proposals or are refused.
extension CaptureTools {
    // MARK: - Reading the answer

    /// The LLM's tool calls read as pending Proposals, and the calls that were refused.
    public struct Reading: Hashable, Sendable {
        public var proposals: [Proposal]
        public var rejectedCalls: [RejectedToolCall]
    }

    /// Turns the LLM's tool calls into pending Proposals. Refused (and recorded): calls to tools that
    /// are not allowed create commands (Capture never changes existing items), `create_project` unless the
    /// transcript asked for a new project, unreadable arguments and missing titles. A Project key that
    /// names no existing Project is removed, so Proposals assign only existing Projects; so is a label that Tasks of
    /// the Project do not have. Labels are kept by id, which outlasts a new name. Times without an
    /// offset are in `timeZone`.
    public static func read(
        _ calls: [LLMToolCall],
        projects: [Project],
        labels: [TaskLabel] = [],
        allowsNewProject: Bool,
        timeZone: TimeZone,
        newID: () -> UUID = UUID.init
    ) -> Reading {
        read(
            calls, existing: Existing(projects: projects, labels: labels), allowsNewProject: allowsNewProject,
            timeZone: timeZone, newID: newID)
    }

    /// Reads the calls of a Note's Task generation: only `create_task` is accepted. Every Task links back
    /// to `note` and, when the LLM gave no Project, gets the Note's Project (`noteProjectKey`).
    public static func readNoteTasks(
        _ calls: [LLMToolCall],
        note: Note.ID,
        noteProjectKey: String?,
        projects: [Project],
        labels: [TaskLabel] = [],
        timeZone: TimeZone,
        newID: () -> UUID = UUID.init
    ) -> Reading {
        var reading = read(
            calls, existing: Existing(projects: projects, labels: labels, usualProjectKey: noteProjectKey),
            allowsNewProject: false, timeZone: timeZone,
            offered: (names: [CreateTask.name], reason: onlyTasksReason), newID: newID)
        for index in reading.proposals.indices {
            guard case .createTask(var command) = reading.proposals[index].command else { continue }
            command.note = note
            reading.proposals[index].command = .createTask(command)
        }
        return reading
    }

    /// What a call can refer to.
    private struct Existing {
        var projects: [Project]
        var labels: [TaskLabel]
        /// The Project of a Task when the LLM names none.
        var usualProjectKey: String?

        /// The Project key if it names an existing Project (in that Project's spelling), else nil.
        func key(_ key: String?) -> String? {
            key.flatMap { key in projects.first { $0.key.caseInsensitiveCompare(key) == .orderedSame }?.key }
        }

        /// The ids of the labels with these names that Tasks of the Project can have; nil for none.
        func labelIDs(named names: [String], projectKey: String?) -> [String]? {
            let project = projects.first { $0.key == projectKey }?.id
            var ids: [String] = []
            for name in names.map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }) {
                let named = labels.filter { $0.hasName(name) && ($0.projectID == nil || $0.projectID == project) }
                guard let label = named.first(where: { $0.projectID != nil }) ?? named.first,
                      !ids.contains(label.id.uuidString) else { continue }
                ids.append(label.id.uuidString)
            }
            return ids.isEmpty ? nil : ids
        }
    }

    /// `read`, refusing (with `offered.reason`) every call whose tool is not in `offered.names`.
    private static func read(
        _ calls: [LLMToolCall],
        existing: Existing,
        allowsNewProject: Bool,
        timeZone: TimeZone,
        offered: (names: Set<String>, reason: String)? = nil,
        newID: () -> UUID = UUID.init
    ) -> Reading {
        var reading = Reading(proposals: [], rejectedCalls: [])
        for call in calls {
            if let offered, !offered.names.contains(call.name) {
                reading.rejectedCalls.append(
                    RejectedToolCall(name: call.name, arguments: call.arguments, reason: offered.reason))
                continue
            }
            let found = command(
                from: call, existing: existing, allowsNewProject: allowsNewProject, timeZone: timeZone)
            switch found {
            case .success(let command):
                reading.proposals.append(Proposal(id: newID(), command: command))
            case .failure(let refusal):
                reading.rejectedCalls.append(
                    RejectedToolCall(name: call.name, arguments: call.arguments, reason: refusal.reason))
            }
        }
        return reading
    }

    private struct Refusal: Error {
        var reason: String
    }

    private static func command(
        from call: LLMToolCall, existing: Existing, allowsNewProject: Bool, timeZone: TimeZone
    ) -> Result<ProposedCommand, Refusal> {
        do {
            switch call.name {
            case CreateTask.name:
                return .success(.createTask(try task(from: call.arguments, existing: existing)))
            case CreateEvent.name:
                return .success(.createEvent(try event(from: call.arguments, timeZone: timeZone)))
            case CreateNote.name:
                return .success(.createNote(try note(from: call.arguments, existing: existing)))
            case CreateProject.name:
                return .success(.createProject(try project(from: call.arguments, allowed: allowsNewProject)))
            default:
                throw Refusal(reason: notAllowedReason)
            }
        } catch let refusal as Refusal {
            return .failure(refusal)
        } catch {
            return .failure(Refusal(reason: unreadableReason))
        }
    }

    /// The `create_task` arguments Capture offers. A priority or labels it cannot use are left out: they are no
    /// reason to lose the Task.
    fileprivate struct TaskArguments {
        var title: String
        var projectKey: String?
        var deadline: Day?
        var plannedDate: Day?
        var priority: Priority?
        var labels: [String]
    }

    /// A Capture's Task lands in Backlog.
    private static func task(from arguments: String, existing: Existing) throws -> CreateTask {
        let parsed = try decode(TaskArguments.self, from: arguments)
        let projectKey = existing.key(parsed.projectKey) ?? existing.usualProjectKey
        return CreateTask(
            title: try title(parsed.title), projectKey: projectKey, deadline: parsed.deadline,
            plannedDate: parsed.plannedDate, priority: parsed.priority,
            labels: existing.labelIDs(named: parsed.labels, projectKey: projectKey))
    }

    private static func note(from arguments: String, existing: Existing) throws -> CreateNote {
        var command = try decode(CreateNote.self, from: arguments)
        command.title = try title(command.title)
        let body = command.body?.trimmingCharacters(in: .whitespacesAndNewlines)
        command.body = body?.isEmpty == false ? body : nil
        command.projectKey = existing.key(command.projectKey)
        return command
    }

    private static func project(from arguments: String, allowed: Bool) throws -> CreateProject {
        guard allowed else { throw Refusal(reason: noNewProjectReason) }
        var command = try decode(CreateProject.self, from: arguments)
        command.name = try title(command.name)
        command.key = command.key.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let starterTasks = (command.starterTasks ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        command.starterTasks = starterTasks.isEmpty ? nil : starterTasks
        return command
    }

    private static func title(_ text: String) throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw Refusal(reason: "It has no title.") }
        return trimmed
    }

    private static func decode<T: Decodable>(_ type: T.Type, from arguments: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(arguments.utf8))
    }

    // MARK: - Events

    /// The `create_event` arguments as Capture offers them: local times, the end optional.
    private struct EventArguments: Decodable {
        var title: String
        var start: String
        var end: String?
        var isAllDay: Bool?
        var notes: String?
    }

    /// An Event from local (or offset) times: a timed Event without an end lasts an hour; an all-day
    /// Event runs from its start day through its end day (default: one day).
    private static func event(from arguments: String, timeZone: TimeZone) throws -> CreateEvent {
        let parsed = try decode(EventArguments.self, from: arguments)
        let eventTitle = try title(parsed.title)
        guard let start = moment(parsed.start, in: timeZone) else { throw Refusal(reason: unreadableReason) }
        let end = try parsed.end.map { text in
            guard let found = moment(text, in: timeZone) else { throw Refusal(reason: unreadableReason) }
            return found
        }
        let notes = parsed.notes?.trimmingCharacters(in: .whitespacesAndNewlines)
        let isAllDay = parsed.isAllDay ?? start.isDayOnly
        let startDate: Date
        let endDate: Date
        if isAllDay {
            let firstDay = Day(containing: start.date, in: timeZone)
            let lastDay = end.map { Day(containing: $0.date, in: timeZone) } ?? firstDay
            startDate = firstDay.start(in: timeZone)
            endDate = max(lastDay, firstDay).adding(days: 1).start(in: timeZone)
        } else {
            startDate = start.date
            endDate = end?.date ?? start.date.addingTimeInterval(3600)
        }
        guard endDate > startDate else { throw Refusal(reason: "The Event ends before it starts.") }
        return CreateEvent(
            calendarID: nil, title: eventTitle, start: startDate, end: endDate, isAllDay: isAllDay,
            notes: notes?.isEmpty == false ? notes : nil)
    }

    /// A day (`2026-12-18`), a local time (`2026-12-18T10:00`, seconds optional) in `timeZone`,
    /// or an ISO 8601 time with an offset (`2026-12-18T10:00:00+02:00`, `…Z`).
    static func moment(_ text: String, in timeZone: TimeZone) -> (date: Date, isDayOnly: Bool)? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let day = Day(text), day.isValid { return (day.start(in: timeZone), true) }
        let withOffset = ISO8601DateFormatter()
        if let date = withOffset.date(from: text) { return (date, false) }
        withOffset.formatOptions.insert(.withFractionalSeconds)
        if let date = withOffset.date(from: text) { return (date, false) }
        let local = DateFormatter()
        local.locale = Locale(identifier: "en_US_POSIX")
        local.timeZone = timeZone
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm"] {
            local.dateFormat = format
            if let date = local.date(from: text) { return (date, false) }
        }
        return nil
    }
}

extension CaptureTools.TaskArguments: Decodable {
    private enum CodingKeys: String, CodingKey {
        case title, projectKey, deadline, plannedDate, priority, labels
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.decode(String.self, forKey: .title)
        projectKey = try container.decodeIfPresent(String.self, forKey: .projectKey)
        deadline = try container.decodeIfPresent(Day.self, forKey: .deadline)
        plannedDate = try container.decodeIfPresent(Day.self, forKey: .plannedDate)
        priority = (try? container.decode(String.self, forKey: .priority))
            .flatMap { Priority(rawValue: $0.lowercased()) }
        labels = (try? container.decode([String].self, forKey: .labels)) ?? []
    }
}
