import Foundation
import MCP
import OrganaiserCore

/// The organizer's MCP server: one tool per command of the command layer.
///
/// The tool list is generated from `CommandCatalog.all`, so a command added there is a tool
/// without any MCP code: its name is the tool name, `Command.summary` the description, and its
/// input schema is derived from the command's fields (`ArgumentSchema.arguments(of:)`).
/// Every call runs as `Actor.agent`, named after the MCP client.
public enum OrganaiserMCPServer {
    static let instructions = """
        Organaiser is the user's personal organizer: a Tracker (Tasks on a board; each Project has its own \
        Statuses) and the Activity log of every change. list_tasks filters, groups and \
        orders Tasks like the app's views. An epic gathers Tasks of a Project, with milestones as its stages. \
        A Project can plan in sprints: list_sprints shows them, and update_tasks puts Tasks into one. \
        Each tool is one command; read tools (list_*) are safe to call any time. \
        Your changes apply directly and appear in the Activity log as made by an Agent; \
        the user can undo them. Refer to Tasks by Task key (e.g. T-12); \
        get_task returns one with its subtasks and its timeline of Comments and changes, create_comment writes a \
        Comment on it, and create_tasks creates Tasks with their subtasks in one step.
        """

    /// A server with a tool for every command in `catalog`, running commands on `commands` as the Agent.
    /// Throws when a command's argument schema cannot be derived (a contract test prevents that).
    public static func makeServer(
        commands: CommandLayer,
        catalog: [any Command.Type] = CommandCatalog.all,
        version: String = "0"
    ) async throws -> Server {
        let server = Server(
            info: Implementation(name: "organaiser", version: version, title: "Organaiser"),
            instructions: instructions,
            admissionCheck: { context in
                // Runs when an Agent connects. Failing to remember it is no reason to refuse it.
                guard let name = context.clientInfo?.name else { return }
                try? await commands.noteConnectedAgent(named: name)
            })
        for command in catalog {
            let tool = try CommandTool(command)
            await server.addTool(tool.definition) { arguments, context in
                try await tool.call(arguments, as: .agent(name: context.clientInfo?.name), on: commands)
            }
        }
        return server
    }
}
