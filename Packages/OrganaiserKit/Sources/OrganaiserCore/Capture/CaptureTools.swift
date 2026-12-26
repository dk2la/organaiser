import Foundation

/// What Capture offers the LLM and how it reads the answer: the allowed create commands as tools,
/// the instructions with the current date, time zone and existing Projects and labels, and the translation of
/// tool calls into Proposals (refusing everything else).
public enum CaptureTools {
    /// The commands Capture may always propose, in the order they are offered.
    static let everydayCommands: [any Command.Type] = [
        CreateTask.self, CreateEvent.self, CreateNote.self
    ]

    /// Why a call to a tool that is not an allowed create command is refused.
    static let notAllowedReason =
        "Capture only creates Events, Tasks (with their Deadline and Planned date), Notes and new Projects."
    static let unreadableReason = "Its arguments could not be read."
    static let noNewProjectReason = "The transcript does not ask for a new Project."

    // MARK: - Tools

    /// The commands Capture may propose, as tools: `create_project` only when the transcript
    /// explicitly asks for a new project (`allowsNewProject`). A Project key argument may only name
    /// an existing Project; without Projects it is left out. The same goes for labels.
    public static func tools(
        projects: [Project], labels: [TaskLabel] = [], allowsNewProject: Bool = false
    ) -> [LLMTool] {
        var tools = everydayCommands.map { tool($0, projects: projects, labels: labels) }
        if allowsNewProject { tools.append(tool(CreateProject.self, projects: projects, labels: labels)) }
        return tools
    }

    /// Whether the transcript explicitly asks for a new project: an instruction such as "New project
    /// Garden: …", "Start a new project called Garden" or "Создай новый проект Сад". Only then may Capture
    /// propose a Project; otherwise it assigns existing Projects only. A mention ("review the new project
    /// proposal", "в новом проекте …") does not count: the phrase must open a sentence, possibly after a
    /// verb such as "create" or "start", and be followed by the Project's name.
    public static func asksForNewProject(_ transcript: String) -> Bool {
        transcript.range(of: newProjectInstruction, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static let newProjectInstruction: String = {
        let sentenceStart = #"(?:^|[.!?;\n]\s*)"#
        let englishVerb = #"(?:(?:please\s+|let'?s\s+|let\s+us\s+|i\s+want\s+to\s+)?"#
            + #"(?:create|start|make|add|open|begin|set\s+up)\s+)?(?:a\s+)?"#
        let russianVerb = #"(?:(?:давай\s+)?(?:создай|создать|создадим|заведи|завести|заведём|начни|начать|"#
            + #"начнём|открой|открыть|добавь|добавить|сделай|сделать)\s+(?:мне\s+)?)?"#
        // The Project's name follows: after "called"/"named", a colon, dash or quote, or as words that do
        // not make the phrase a statement about some project ("the new project is going well").
        let statement = #"(?:is|was|has|had|will|would|went|goes|looks|seems|needs|proposal|plan|review|"#
            + #"status|update|meeting|идёт|идет|шёл|шел|был|была|будет|выглядит|нужно|надо)\b"#
        let name = #"(?:\s*(?:called\b|named\b|под\s+названием|с\s+названием|[:\-—–«"“„])|\s+(?!"#
            + statement + #")\S)"#
        return sentenceStart + "(?:" + englishVerb + #"new\s+project"# + "|" + russianVerb + #"новый\s+проект"# + ")"
            + name
    }()

    // MARK: - Instructions

    /// The system instructions for one Capture.
    public static func instructions(
        projects: [Project], labels: [TaskLabel] = [], now: Date, timeZone: TimeZone, allowsNewProject: Bool = false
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
            \(labelLine(labels, projects: projects))
            Make one tool call for each separate thing the user mentions:
            - create_task for something the user has to do; add deadline when they say by when it must be done \
            and plannedDate when they say on which day they will do it; add priority only when they say how urgent or \
            important it is.
            - create_event for an appointment, meeting or trip at a time or on days (isAllDay for whole days; \
            then start and end are days, end being the last day).
            - create_note for an idea or information to keep; structure its body in Markdown.
            Only create new items: never change existing Tasks or other items, even when the user names one.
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

    /// Which labels exist, and which of them are only for one Project.
    private static func labelLine(_ labels: [TaskLabel], projects: [Project]) -> String {
        guard !labels.isEmpty else { return "The user has no labels: never mention one." }
        let shared = labels.filter { $0.projectID == nil }.map(\.name)
        var parts = shared.isEmpty ? [] : ["for every Task: " + shared.joined(separator: ", ")]
        for project in projects {
            let own = labels.filter { $0.projectID == project.id }.map(\.name)
            if !own.isEmpty { parts.append("only with projectKey \(project.key): " + own.joined(separator: ", ")) }
        }
        return "Existing labels, " + parts.joined(separator: "; ")
            + ". Add labels to a Task only when the text names them or clearly asks for them. Never invent labels."
    }

    // MARK: - Tasks and Events from a Note

    /// The commands a Note is turned into.
    static let noteCommands: [any Command.Type] = [CreateTask.self, CreateEvent.self]

    /// Why a call to another tool is refused when finding Tasks and Events in a Note.
    static let onlyTasksAndEventsReason = "In a Note, only Tasks and Events are looked for."

    /// The tools offered when finding Tasks and Events in a Note.
    public static func noteTools(projects: [Project], labels: [TaskLabel] = []) -> [LLMTool] {
        noteCommands.map { tool($0, projects: projects, labels: labels) }
    }

    /// What the LLM reads when finding Tasks and Events in a Note: the Note's title and Markdown text.
    public static func noteText(_ note: Note) -> String {
        note.body.isEmpty ? note.title : "\(note.title)\n\n\(note.body)"
    }

    /// The system instructions for finding Tasks and Events in a Note in `project` (nil: no Project).
    /// - Parameter added: the titles of what the user added from the Note before.
    public static func noteInstructions(
        project: Project?, projects: [Project], labels: [TaskLabel] = [], added: [String] = [], now: Date,
        timeZone: TimeZone
    ) -> String {
        let projectLine = if let project {
            "The Note belongs to Project \(project.key) (\(project.name)); its Tasks go there. "
                + "Use projectKey only when a Task clearly belongs to another of these Projects: "
                + projects.map { "\($0.key): \($0.name)" }.joined(separator: "; ") + "."
        } else if projects.isEmpty {
            "The user has no Projects yet: leave projectKey out."
        } else {
            "Existing Projects (key: name): " + projects.map { "\($0.key): \($0.name)" }.joined(separator: "; ")
                + ". Use projectKey only for one of these, when the Note clearly refers to it; otherwise leave it out."
        }
        let addedLine = added.isEmpty
            ? "" : "\nAlready added from this Note, leave them out: "
                + added.map { "“\($0)”" }.joined(separator: ", ") + "."
        return """
            You find Tasks and Events in the user's Note (Markdown, in Russian, English or both) for their personal \
            organizer: one create_task call for each concrete thing the Note says has to be done, and one create_event \
            call for each appointment or meeting it gives a time of day for, never both for the same thing.
            \(calendarLines(now: now, timeZone: timeZone))
            Add deadline or plannedDate (YYYY-MM-DD) only when the Note says by when or on which day, and priority \
            only when it says how urgent or important the Task is. Add an Event's end only when the Note says when it \
            ends or how long it takes.
            \(projectLine) Never invent Projects.
            \(labelLine(labels, projects: projects))
            Write each title short, in the language of the Note, without the date and the time. Leave out what the \
            Note marks as done (- [x]). If the Note contains nothing to do and no Event, call no tool.\(addedLine)
            """
    }

    // MARK: - Schemas

    private static func tool(
        _ command: any Command.Type, projects: [Project], labels: [TaskLabel]
    ) -> LLMTool {
        // Catalog commands always have a schema (ArgumentSchemaTests checks it).
        var parameters = (try? ArgumentSchema.arguments(of: command)) ?? .object([])
        if case .object(let properties) = parameters {
            parameters = .object(properties.compactMap {
                adjusted($0, of: command.name, projects: projects, labels: labels)
            })
        }
        return LLMTool(name: command.name, description: command.summary, parameters: parameters)
    }

    /// An argument as Capture offers it, or nil when Capture leaves it out.
    private static func adjusted(
        _ property: ArgumentProperty, of commandName: String, projects: [Project], labels: [TaskLabel]
    ) -> ArgumentProperty? {
        var result = property
        switch (commandName, property.name) {
        case (_, "projectKey"):
            guard !projects.isEmpty else { return nil }
            result.schema = .oneOf(projects.map(\.key))
        case (CreateTask.name, "labels"):
            guard !labels.isEmpty else { return nil }
            var names: [String] = []
            for label in labels where !names.contains(label.name) { names.append(label.name) }
            result.schema = .array(items: .oneOf(names))
            result.description = "Existing labels for the Task; omit for none."
        case (CreateEvent.name, "calendarID"), (CreateEvent.name, "recurrence"), (CreateTask.name, "note"),
            (CreateTask.name, "statusID"), (CreateTask.name, "parent"), (CreateTask.name, "clear"):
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
        default:
            break
        }
        return result
    }
}
