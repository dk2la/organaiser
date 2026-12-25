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
    case savedView
    case newTaskDialog
    case notes
    case calendar
    case capture
    case logAndTrash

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
        case .savedView: "Saved Views"
        case .newTaskDialog: "New Task Dialog"
        case .notes: "Notes"
        case .calendar: "Calendar"
        case .capture: "Capture"
        case .logAndTrash: "Activity log and Trash"
        }
    }

    public var actions: [AppAction] { AppAction.allCases.filter { $0.group == self } }

    /// Those the shortcut sheet lists.
    public var actionsWithKeys: [AppAction] { actions.filter { !$0.shortcuts.isEmpty } }
}

extension AppAction {
    public var group: ActionGroup {
        switch self {
        case .commandPalette, .showSettings, .search, .switchLayout, .addFilter, .displayOptions, .undo: .general
        case .newTask, .newNote, .newEvent, .newProject, .quickEntry, .dictate: .create
        case .showArea, .goToToday, .showShortcuts: .goTo
        case .highlightPrevious, .highlightNext, .highlightPreviousColumn, .highlightNextColumn: .highlight
        case .toggleSelection, .extendSelection, .extendSelectionUp, .extendSelectionDown, .selectAll,
             .clearSelection: .select
        case .openTask, .peek, .changeStatus, .setPriority, .setEstimate, .setLabels, .setAgent, .setDeadline,
             .setPlannedDate, .moveToProject, .setEpic, .setSprint, .copyBranchName, .moveToTrash: .task
        case .addSubtask, .setParent, .setBlockedBy, .setBlocks, .setRelated, .setDuplicateOf: .connections
        case .saveView, .saveViewChanges, .resetView, .pinView, .editView, .duplicateView, .moveViewUp, .moveViewDown,
             .deleteView: .savedView
        case .createTask: .newTaskDialog
        case .findTasks, .showTranscript, .cleanUpText: .notes
        case .moveUp, .moveDown, .moveToTop, .moveToBottom: .order
        case .showToday, .showPrevious, .showNext, .showWeek, .showMonth, .changeEventDate,
             .deleteEvent: .calendar
        case .makeProposals, .toggleRecording: .capture
        case .undoEntry, .restore, .deletePermanently, .emptyTrash: .logAndTrash
        }
    }

    /// Other words the command palette finds the action by.
    var otherWords: [String] {
        switch self {
        case .newTask, .newNote, .newEvent, .newProject: ["Create", "Add"]
        case .quickEntry: ["Write a Note"]
        case .dictate: ["Speak", "Record", "Voice", "Microphone"]
        case .showArea: ["Go to", "Open"]
        case .moveToTrash: ["Delete", "Remove"]
        case .setDeadline: ["Due Date"]
        case .setAgent: ["Assign"]
        case .setEstimate: ["Points"]
        case .setParent: ["Make a Subtask of"]
        case .setBlockedBy, .setBlocks, .setRelated, .setDuplicateOf: ["Add Relation"]
        case .setSprint: ["Cycle"]
        case .findTasks: ["Generate Tasks", "Add"]
        case .showTranscript: ["Dictation", "Verbatim", "What I Said"]
        case .cleanUpText: ["Dictation", "Try Again", "Fillers"]
        case .copyBranchName: ["Git", "GitHub"]
        case .switchLayout: ["Layout", "View"]
        case .displayOptions: ["Group", "Order", "Swimlanes", "View"]
        case .showWeek, .showMonth: ["View"]
        case .changeEventDate: ["Reschedule"]
        case .deleteEvent: ["Remove"]
        case .showShortcuts: ["Help", "Keys"]
        case .showSettings: ["Preferences"]
        case .saveView: ["Create View"]
        case .resetView: ["Discard Changes"]
        case .pinView: ["Unpin", "Favorite"]
        case .editView: ["Rename View", "Change Icon"]
        case .deleteView: ["Remove View"]
        case .search: ["Find", "Filter"]
        default: []
        }
    }
}

extension AppAction {
    /// Whether it acts on the highlight, the selection or the Tasks of the Tracker's list.
    var isForTrackerItems: Bool {
        switch group {
        case .highlight, .select, .task, .connections, .order: self != .clearSelection
        default: false
        }
    }
}
