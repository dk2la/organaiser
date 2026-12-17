/// All Projects, sorted by name.
public struct ListProjects: Query {
    public static let name = "list_projects"
    public static let summary = "List all Projects, sorted by name, with their Project keys."

    public init() {}

    public func execute(in context: inout CommandContext) throws(CommandError) -> [Project] {
        context.state.orderedProjects
    }
}
