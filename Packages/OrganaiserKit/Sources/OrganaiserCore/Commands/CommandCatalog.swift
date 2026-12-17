/// Every command type of the command layer. The MCP server generates its tool list from it,
/// so add each new command here.
public enum CommandCatalog {
    public static let all: [any Command.Type] = [
        CreateTask.self,
        ListBoard.self,
        GetTask.self,
        EditTask.self,
        SetTaskPriority.self,
        SetTaskDeadline.self,
        MoveTask.self,
        ListActivityLog.self,
        UndoChange.self,
        ListCalendars.self,
        ListEvents.self
    ]
}
