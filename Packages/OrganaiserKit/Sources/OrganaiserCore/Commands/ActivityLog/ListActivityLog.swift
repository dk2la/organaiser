/// The Activity log, newest first.
public struct ListActivityLog: Query {
    public static let name = "list_activity_log"

    public init() {}

    public func execute(in context: inout CommandContext) throws(CommandError) -> [ActivityEntry] {
        context.state.activityLog.reversed()
    }
}
