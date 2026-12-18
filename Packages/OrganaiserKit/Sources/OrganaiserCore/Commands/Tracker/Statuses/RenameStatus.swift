import Foundation

/// Renames a Status. Backlog and Done can be renamed too; they keep their roles.
public struct RenameStatus: Command {
    public static let name = "rename_status"
    public static let summary = """
        Renames a Status (a board column). Any Status can be renamed, Backlog and Done included; \
        they keep their roles. Status names are unique (case-insensitive).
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
        var status = try context.state.status(withID: statusID)
        status.name = try context.state.validatedStatusName(name, excluding: status.id)
        context.state.statuses[status.id] = status
        return status
    }
}
