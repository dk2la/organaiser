import Foundation

/// The Statuses in board order.
public struct ListStatuses: Query {
    public static let name = "list_statuses"
    public static let summary = """
        Lists the Statuses (board columns) in board order with their ids, names and roles. \
        The Status with role "backlog" is where new Tasks land; the one with role "done" marks Tasks complete.
        """

    public init() {}

    public func execute(in context: inout CommandContext) throws(CommandError) -> [Status] {
        context.state.orderedStatuses
    }
}
