/// Every command type of the command layer. The MCP server generates its tool list from it,
/// so add each new command here.
public enum CommandCatalog {
    public static let all: [any Command.Type] = [
        CreateTask.self,
        MoveTask.self,
        ListStatuses.self,
        CreateStatus.self,
        RenameStatus.self,
        MoveStatus.self,
        DeleteStatus.self,
        ListBoard.self,
        ListActivityLog.self,
        UndoChange.self,
        ListCalendars.self,
        ListEvents.self,
        CreateEvent.self,
        UpdateEvent.self,
        MoveEvent.self,
        DeleteEvent.self
    ]
}
