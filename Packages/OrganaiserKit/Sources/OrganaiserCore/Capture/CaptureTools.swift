import Foundation

/// What Capture offers the LLM and how it reads the answer: the create commands as tools,
/// the instructions with the current date, time zone and existing Projects, and the
/// translation of tool calls into Proposals.
public enum CaptureTools {
    /// The create commands Capture may propose, as tools. The Project key argument may only
    /// name an existing Project; without Projects it is left out.
    public static func tools(projects: [Project]) -> [LLMTool] {
        [tool(CreateTask.self, projects: projects)]
    }

    /// The system instructions for one Capture.
    public static func instructions(projects: [Project], now: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "EEEE, d MMMM yyyy, HH:mm"
        let offset = timeZone.secondsFromGMT(for: now)
        let utc = String(
            format: "UTC%@%02d:%02d", offset < 0 ? "-" : "+", abs(offset) / 3600, abs(offset) % 3600 / 60)
        let projectList = projects.isEmpty
            ? "The user has no Projects yet: leave projectKey out."
            : "Existing Projects (key: name): "
                + projects.map { "\($0.key): \($0.name)" }.joined(separator: "; ")
                + ". Use projectKey only for one of these, when the user clearly refers to it; otherwise leave it out."
        return """
            You turn the user's voice transcript into items for their personal organizer. \
            The transcript may be in Russian, English or both.
            Now: \(formatter.string(from: now)), time zone \(timeZone.identifier) (\(utc)).
            \(projectList) Never invent Projects.
            Call create_task once for each separate thing the user has to do. Write each title short, \
            in the language the user spoke, without filler words. \
            If the transcript contains nothing to do, call no tool.
            """
    }

    /// Turns the LLM's tool calls into pending Proposals. Calls to tools that were not offered,
    /// with unreadable arguments or without a title are dropped; a Project key that names
    /// no existing Project is removed, so Proposals assign only existing Projects.
    public static func proposals(
        from calls: [LLMToolCall], projects: [Project], newID: () -> UUID = UUID.init
    ) -> [Proposal] {
        calls.compactMap { call in
            command(from: call, projects: projects).map { Proposal(id: newID(), command: $0) }
        }
    }

    private static func command(from call: LLMToolCall, projects: [Project]) -> ProposedCommand? {
        switch call.name {
        case CreateTask.name:
            guard var command = decode(CreateTask.self, from: call.arguments) else { return nil }
            command.title = command.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !command.title.isEmpty else { return nil }
            command.projectKey = command.projectKey.flatMap { key in
                projects.first { $0.key.caseInsensitiveCompare(key) == .orderedSame }?.key
            }
            return .createTask(command)
        default:
            return nil
        }
    }

    private static func decode<T: Decodable>(_ type: T.Type, from arguments: String) -> T? {
        try? JSONDecoder().decode(type, from: Data(arguments.utf8))
    }

    private static func tool(_ command: any Command.Type, projects: [Project]) -> LLMTool {
        // Catalog commands always have a schema (ArgumentSchemaTests checks it).
        var parameters = (try? ArgumentSchema.arguments(of: command)) ?? .object([])
        if case .object(let properties) = parameters {
            parameters = .object(properties.compactMap { property in
                guard property.name == "projectKey" else { return property }
                guard !projects.isEmpty else { return nil }
                var restricted = property
                restricted.schema = .oneOf(projects.map(\.key))
                return restricted
            })
        }
        return LLMTool(name: command.name, description: command.summary, parameters: parameters)
    }
}
