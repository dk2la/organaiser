import Foundation

/// The Statuses in board order.
public struct ListStatuses: Query {
    public static let name = "list_statuses"
    public static let summary = """
        Lists the Statuses (board columns) in board order with their ids, names and Status categories. \
        New Tasks land in the first Status of the category backlog. A Task in backlog, unstarted or started is \
        open; completed means finished, canceled means dropped without finishing it.
        """

    public init() {}

    public func execute(in context: inout CommandContext) throws(CommandError) -> [Status] {
        context.state.orderedStatuses
    }
}
