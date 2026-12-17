import Foundation

/// What Capture offers the LLM and how it reads the answer: the allowed create commands as tools,
/// the instructions with the current date, time zone and existing Projects, and the translation of
/// tool calls into Proposals (refusing everything else).
public enum CaptureTools {
    /// The commands Capture may always propose, in the order they are offered.
    static let everydayCommands: [any Command.Type] = [
        CreateTask.self, CreateEvent.self, CreateNote.self, SetTaskDeadline.self, SetTaskPlannedDate.self
    ]

    /// Why a call to a tool that is not an allowed create command is refused.
    static let notAllowedReason = "Capture only creates Events, Tasks, Notes, Deadlines, Planned dates and new Projects."
    static let unreadableReason = "Its arguments could not be read."
    static let noNewProjectReason = "The transcript does not ask for a new Project."

    // MARK: - Tools

    /// The commands Capture may propose, as tools: `create_project` only when the transcript
    /// explicitly asks for a new project (`allowsNewProject`). A Project key argument may only name
    /// an existing Project; without Projects it is left out.
    public static func tools(projects: [Project], allowsNewProject: Bool = false) -> [LLMTool] {
        var tools = everydayCommands.map { tool($0, projects: projects) }
        if allowsNewProject { tools.append(tool(CreateProject.self, projects: projects)) }
        return tools
    }

    /// Whether the transcript explicitly asks for a new project ("new project …", "новый проект …").
    /// Only then may Capture propose a Project; otherwise it assigns existing Projects only.
    public static func asksForNewProject(_ transcript: String) -> Bool {
        transcript.range(
            of: #"\bnew\s+project|\bнов(ый|ого|ому|ым|ом|ая|ую|ые|ых)\s+проект"#,
            options: [.regularExpression, .caseInsensitive]
        ) != nil
    }

    // MARK: - Instructions

    /// The system instructions for one Capture.
    public static func instructions(
        projects: [Project], now: Date, timeZone: TimeZone, allowsNewProject: Bool = false
    ) -> String {
        let projectList = projects.isEmpty
            ? "The user has no Projects yet: leave projectKey out."
            : "Existing Projects (key: name): "
                + projects.map { "\($0.key): \($0.name)" }.joined(separator: "; ")
                + ". Use projectKey only for one of these, when the user clearly refers to it; otherwise leave it out."
        let projectRule = allowsNewProject
            ? "- create_project only for the new project the user explicitly asks for, with a short key "
                + "(2 to 10 letters A–Z, not one of the existing keys) and its first Tasks as starterTasks."
            : "- The user did not ask for a new project: never create one."
        return """
            You turn the user's voice transcript into items for their personal organizer. \
            The transcript may be in Russian, English or both.
            \(calendarLines(now: now, timeZone: timeZone))
            Resolve relative dates and times ("tomorrow at 10", "by Friday", "next Monday") against these days. \
            Write days as YYYY-MM-DD and times as YYYY-MM-DDTHH:MM in the user's time zone, without an offset.
            \(projectList) Never invent Projects.
            Make one tool call for each separate thing the user mentions:
            - create_task for something the user has to do; add deadline when they say by when it must be done \
            and plannedDate when they say on which day they will do it.
            - create_event for an appointment, meeting or trip at a time or on days (isAllDay for whole days; \
            then start and end are days, end being the last day).
            - create_note for an idea or information to keep; structure its body in Markdown.
            - set_task_deadline or set_task_planned_date only when the user names an existing Task by its key \
            (e.g. ORG-12).
            \(projectRule)
            Write each title short, in the language the user spoke, without filler words. \
            If the transcript contains nothing to do, call no tool.
            """
    }

    /// "Now: …, time zone …", today, tomorrow and the two weeks after, so relative days are looked up.
    private static func calendarLines(now: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "EEEE, d MMMM yyyy, HH:mm"
        let offset = timeZone.secondsFromGMT(for: now)
        let utc = String(
            format: "UTC%@%02d:%02d", offset < 0 ? "-" : "+", abs(offset) / 3600, abs(offset) % 3600 / 60)
        let today = Day(containing: now, in: timeZone)
        let later = (2...15).map { dayLine(today.adding(days: $0)) }.joined(separator: "; ")
        return """
            Now: \(formatter.string(from: now)), time zone \(timeZone.identifier) (\(utc)).
            Today: \(dayLine(today)). Tomorrow: \(dayLine(today.adding(days: 1))). The days after: \(later).
            """
    }

    /// "Friday, 18 December 2026 (2026-12-18)".
    private static func dayLine(_ day: Day) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .gmt
        formatter.dateFormat = "EEEE, d MMMM yyyy"
        return "\(formatter.string(from: day.start(in: .gmt))) (\(day))"
    }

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
        var reading = Reading(proposals: [], rejectedCalls: [])
        for call in calls {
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
        let existingKey = { (key: String?) in
            key.flatMap { key in projects.first { $0.key.caseInsensitiveCompare(key) == .orderedSame }?.key }
        }
        do {
            switch call.name {
            case CreateTask.name:
                var command = try decode(CreateTask.self, from: call.arguments)
                command.title = try title(command.title)
                command.projectKey = existingKey(command.projectKey)
                return .success(.createTask(command))
            case CreateEvent.name:
                return .success(.createEvent(try event(from: call.arguments, timeZone: timeZone)))
            case CreateNote.name:
                var command = try decode(CreateNote.self, from: call.arguments)
                command.title = try title(command.title)
                let body = command.body?.trimmingCharacters(in: .whitespacesAndNewlines)
                command.body = body?.isEmpty == false ? body : nil
                command.projectKey = existingKey(command.projectKey)
                return .success(.createNote(command))
            case SetTaskDeadline.name:
                var command = try decode(SetTaskDeadline.self, from: call.arguments)
                guard command.deadline != nil else { throw Refusal(reason: unreadableReason) }
                command.task = try currentKey(of: command.task, in: taskKeys)
                return .success(.setTaskDeadline(command))
            case SetTaskPlannedDate.name:
                var command = try decode(SetTaskPlannedDate.self, from: call.arguments)
                guard command.plannedDate != nil else { throw Refusal(reason: unreadableReason) }
                command.task = try currentKey(of: command.task, in: taskKeys)
                return .success(.setTaskPlannedDate(command))
            case CreateProject.name:
                guard allowsNewProject else { throw Refusal(reason: noNewProjectReason) }
                var command = try decode(CreateProject.self, from: call.arguments)
                command.name = try title(command.name)
                command.key = command.key.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                let starterTasks = (command.starterTasks ?? [])
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                command.starterTasks = starterTasks.isEmpty ? nil : starterTasks
                return .success(.createProject(command))
            default:
                throw Refusal(reason: notAllowedReason)
            }
        } catch let refusal as Refusal {
            return .failure(refusal)
        } catch {
            return .failure(Refusal(reason: unreadableReason))
        }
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

    // MARK: - Schemas

    private static func tool(_ command: any Command.Type, projects: [Project]) -> LLMTool {
        // Catalog commands always have a schema (ArgumentSchemaTests checks it).
        var parameters = (try? ArgumentSchema.arguments(of: command)) ?? .object([])
        if case .object(let properties) = parameters {
            parameters = .object(properties.compactMap { adjusted($0, of: command.name, projects: projects) })
        }
        return LLMTool(name: command.name, description: command.summary, parameters: parameters)
    }

    /// An argument as Capture offers it, or nil when Capture leaves it out.
    private static func adjusted(
        _ property: ArgumentProperty, of commandName: String, projects: [Project]
    ) -> ArgumentProperty? {
        var result = property
        switch (commandName, property.name) {
        case (_, "projectKey"):
            guard !projects.isEmpty else { return nil }
            result.schema = .oneOf(projects.map(\.key))
        case (CreateEvent.name, "calendarID"), (CreateEvent.name, "recurrence"):
            return nil
        case (CreateEvent.name, "start"):
            result.schema = .string()
            result.description = "When the Event starts: YYYY-MM-DDTHH:MM in the user's time zone "
                + "(YYYY-MM-DD for an all-day Event)."
        case (CreateEvent.name, "end"):
            result.schema = .string()
            result.isRequired = false
            result.description = "When the Event ends, written like start (for an all-day Event its last day); "
                + "omit for one hour (or one day)."
        case (SetTaskDeadline.name, "deadline"):
            result.isRequired = true
            result.description = "The day by which the Task must be done, as YYYY-MM-DD."
        case (SetTaskPlannedDate.name, "plannedDate"):
            result.isRequired = true
            result.description = "The day the user intends to work on the Task, as YYYY-MM-DD."
        case (SetTaskDeadline.name, "task"), (SetTaskPlannedDate.name, "task"):
            result.description = "The Task key the user named, e.g. ORG-12."
        default:
            break
        }
        return result
    }
}
