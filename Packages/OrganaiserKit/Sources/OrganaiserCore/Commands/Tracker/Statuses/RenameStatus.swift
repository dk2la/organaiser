import Foundation

/// Renames a Status. It keeps its category.
public struct RenameStatus: Command {
    public static let name = "rename_status"
    public static let summary = """
        Renames a Status (a board column). It keeps its place and its Status category. \
        Status names are unique within the Statuses of one Project (case-insensitive).
        """
    public static let argumentDescriptions = [
        "statusID": "The id of the Status to rename (from list_statuses).",
        "name": "The new name."
    ]

    public var statusID: Status.ID
    public var name: String

    public init(statusID: Status.ID, name: String) {
        self.statusID = statusID
        self.name = name
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> Status {
        var status = try context.state.statusToChange(withID: statusID)
        status.name = try context.state.validatedStatusName(name, in: status.projectID, excluding: status.id)
        context.state.statuses[status.id] = status
        return status
    }
}
