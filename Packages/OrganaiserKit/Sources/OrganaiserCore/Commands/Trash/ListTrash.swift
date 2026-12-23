/// Everything in Trash, most recently deleted first.
public struct ListTrash: Query {
    public static let name = "list_trash"
    public static let summary = """
        List the Tasks, Notes and Projects in Trash, most recently deleted first. A Project's entry counts the \
        Tasks and Notes that went to Trash with it; they are not listed on their own, and nor are the subtasks that a Task took along. Use an entry's id with \
        restore_from_trash or delete_from_trash.
        """

    public init() {}

    public func execute(in context: inout CommandContext) throws(CommandError) -> [TrashEntry] {
        context.state.trashEntries
    }
}
