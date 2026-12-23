/// The actions in groups, for the shortcut sheet and the command palette.
public enum ActionGroup: Hashable, Sendable, CaseIterable {
    case general
    case create
    case goTo
    case highlight
    case select
    case task
    case connections
    case order
    case newTaskDialog
    case calendar
    case notes
    case capture

    public var title: String {
        switch self {
        case .general: "General"
        case .create: "Create"
        case .goTo: "Go to"
        case .highlight: "Move Around"
        case .select: "Select"
        case .task: "Selected or Highlighted Tasks"
        case .connections: "Subtasks and Relations"
        case .order: "Manual Order"
        case .newTaskDialog: "New Task Dialog"
        case .calendar: "Calendar"
        case .notes: "Notes"
        case .capture: "Capture"
        }
    }

    public var actions: [AppAction] { AppAction.allCases.filter { $0.group == self } }
}

extension AppAction {
    public var group: ActionGroup {
        switch self {
        case .commandPalette, .showShortcuts, .search, .switchLayout, .addFilter, .displayOptions, .undo: .general
        case .newTask, .newNote, .newEvent: .create
        case .showArea, .goToToday: .goTo
        case .highlightPrevious, .highlightNext, .highlightPreviousColumn, .highlightNextColumn: .highlight
        case .toggleSelection, .extendSelection, .extendSelectionUp, .extendSelectionDown, .selectAll,
             .clearSelection: .select
        case .openTask, .peek, .changeStatus, .setPriority, .setLabels, .setAgent, .setDeadline, .setPlannedDate,
             .moveToProject, .setEpic, .copyBranchName, .moveToTrash: .task
        case .addSubtask, .setParent, .setBlockedBy, .setBlocks, .setRelated, .setDuplicateOf: .connections
        case .createTask: .newTaskDialog
        case .moveUp, .moveDown, .moveToTop, .moveToBottom: .order
        case .showToday, .showPrevious, .showNext: .calendar
        case .editNote, .saveNote: .notes
        case .makeProposals, .toggleRecording: .capture
        }
    }

    /// Other words the command palette finds the action by.
    var otherWords: [String] {
        switch self {
        case .newTask, .newNote, .newEvent: ["Create", "Add"]
        case .showArea: ["Go to", "Open"]
        case .moveToTrash: ["Delete", "Remove"]
        case .setDeadline: ["Due Date"]
        case .setAgent: ["Assign"]
        case .setParent: ["Make a Subtask of"]
        case .setBlockedBy, .setBlocks, .setRelated, .setDuplicateOf: ["Add Relation"]
        case .copyBranchName: ["Git", "GitHub"]
        case .switchLayout: ["Layout", "View"]
        case .displayOptions: ["Group", "Order", "Swimlanes", "View"]
        case .showShortcuts: ["Help"]
        case .search: ["Find", "Filter"]
        default: []
        }
    }
}
