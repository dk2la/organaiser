import Foundation

/// Reading the LLM's answer: tool calls become Proposals or are refused.
extension CaptureTools {
    // MARK: - Reading the answer

    /// The LLM's tool calls read as pending Proposals, and the calls that were refused.
    public struct Reading: Hashable, Sendable {
        public var proposals: [Proposal]
        public var rejectedCalls: [RejectedToolCall]
    }

    /// The Task references (`task` argument, trimmed) of the Deadline and Planned date calls, to look up
    /// before `read`.
    public static func taskReferences(in calls: [LLMToolCall]) -> [String] {
        struct TaskArgument: Decodable { var task: String }
        return calls
            .filter { [SetTaskDeadline.name, SetTaskPlannedDate.name].contains($0.name) }
            .compactMap { try? decode(TaskArgument.self, from: $0.arguments).task }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    /// Turns the LLM's tool calls into pending Proposals. Refused (and recorded): calls to tools that
    /// are not allowed create commands, `create_project` unless the transcript asked for a new project,
    /// a Deadline or Planned date for a Task not in `taskKeys` (reference -> current Task key),
    /// unreadable arguments and missing titles. A Project key that names no existing Project is removed,
    /// so Proposals assign only existing Projects. Times without an offset are in `timeZone`.
    public static func read(
        _ calls: [LLMToolCall],
        projects: [Project],
        taskKeys: [String: TaskKey] = [:],
        allowsNewProject: Bool,
        timeZone: TimeZone,
        newID: () -> UUID = UUID.init
    ) -> Reading {
        read(
            calls, projects: projects, taskKeys: taskKeys, allowsNewProject: allowsNewProject, timeZone: timeZone,
            offered: nil, newID: newID)
    }

    /// Reads the calls of a Note's Task generation: only `create_task` is accepted. Every Task links back
    /// to `note` and, when the LLM gave no Project, gets the Note's Project (`noteProjectKey`).
    public static func readNoteTasks(
        _ calls: [LLMToolCall],
        note: Note.ID,
        noteProjectKey: String?,
        projects: [Project],
        timeZone: TimeZone,
        newID: () -> UUID = UUID.init
    ) -> Reading {
        var reading = read(
            calls, projects: projects, allowsNewProject: false, timeZone: timeZone,
            offered: (names: [CreateTask.name], reason: onlyTasksReason), newID: newID)
        for index in reading.proposals.indices {
            guard case .createTask(var command) = reading.proposals[index].command else { continue }
            command.note = note
            command.projectKey = command.projectKey ?? noteProjectKey
            reading.proposals[index].command = .createTask(command)
        }
        return reading
    }

    /// `read`, refusing (with `offered.reason`) every call whose tool is not in `offered.names`.
    private static func read(
        _ calls: [LLMToolCall],
        projects: [Project],
        taskKeys: [String: TaskKey] = [:],
        allowsNewProject: Bool,
        timeZone: TimeZone,
        offered: (names: Set<String>, reason: String)?,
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
                from: call, projects: projects, taskKeys: taskKeys, allowsNewProject: allowsNewProject,
                timeZone: timeZone)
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
        from call: LLMToolCall, projects: [Project], taskKeys: [String: TaskKey], allowsNewProject: Bool,
        timeZone: TimeZone
    ) -> Result<ProposedCommand, Refusal> {
        do {
            switch call.name {
            case CreateTask.name:
                return .success(.createTask(try task(from: call.arguments, projects: projects)))
            case CreateEvent.name:
                return .success(.createEvent(try event(from: call.arguments, timeZone: timeZone)))
            case CreateNote.name:
                return .success(.createNote(try note(from: call.arguments, projects: projects)))
            case SetTaskDeadline.name:
                return .success(.setTaskDeadline(try deadline(from: call.arguments, taskKeys: taskKeys)))
            case SetTaskPlannedDate.name:
                return .success(.setTaskPlannedDate(try plannedDate(from: call.arguments, taskKeys: taskKeys)))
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

    /// The Project key if it names an existing Project (in that Project's spelling), else nil.
    private static func existingKey(_ key: String?, in projects: [Project]) -> String? {
        key.flatMap { key in projects.first { $0.key.caseInsensitiveCompare(key) == .orderedSame }?.key }
    }

    private static func task(from arguments: String, projects: [Project]) throws -> CreateTask {
        var command = try decode(CreateTask.self, from: arguments)
        command.title = try title(command.title)
        command.projectKey = existingKey(command.projectKey, in: projects)
        // Not offered to the LLM: a Capture's Task lands in Backlog and links to no Note.
        command.statusID = nil
        command.note = nil
        return command
    }

    private static func note(from arguments: String, projects: [Project]) throws -> CreateNote {
        var command = try decode(CreateNote.self, from: arguments)
        command.title = try title(command.title)
        let body = command.body?.trimmingCharacters(in: .whitespacesAndNewlines)
        command.body = body?.isEmpty == false ? body : nil
        command.projectKey = existingKey(command.projectKey, in: projects)
        return command
    }

    private static func deadline(from arguments: String, taskKeys: [String: TaskKey]) throws -> SetTaskDeadline {
        var command = try decode(SetTaskDeadline.self, from: arguments)
        guard command.deadline != nil else { throw Refusal(reason: unreadableReason) }
        command.task = try currentKey(of: command.task, in: taskKeys)
        return command
    }

    private static func plannedDate(
        from arguments: String, taskKeys: [String: TaskKey]
    ) throws -> SetTaskPlannedDate {
        var command = try decode(SetTaskPlannedDate.self, from: arguments)
        guard command.plannedDate != nil else { throw Refusal(reason: unreadableReason) }
        command.task = try currentKey(of: command.task, in: taskKeys)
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

    /// The current key of the existing Task `reference` names; Capture never changes other Tasks.
    private static func currentKey(of reference: String, in taskKeys: [String: TaskKey]) throws -> String {
        let trimmed = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw Refusal(reason: unreadableReason) }
        guard let key = taskKeys[trimmed] else { throw Refusal(reason: "There is no Task \(trimmed.uppercased()).") }
        return key.description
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
