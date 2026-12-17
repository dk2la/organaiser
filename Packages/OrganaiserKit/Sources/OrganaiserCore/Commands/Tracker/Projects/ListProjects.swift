/// All Projects, sorted by name.
public struct ListProjects: Query {
    public static let name = "list_projects"

    public init() {}

    public func execute(in context: inout CommandContext) throws(CommandError) -> [Project] {
        context.state.orderedProjects
    }
}
