import OrganaiserCore

extension TaskPropertyIcon {
    /// The icon of an action where actions are listed beside Tasks and Projects, as in the command palette.
    public init(_ action: AppAction) {
        if let property = EditableProperty.allCases.first(where: { $0.action == action }) {
            self.init(property)
        } else if let connection = TaskConnection.allCases.first(where: { $0.action == action }) {
            self.init(.connection(connection))
        } else {
            self = .symbol(action.systemImage)
        }
    }
}

private extension AppAction {
    /// An SF Symbol.
    var systemImage: String {
        switch self {
        case .showArea(let area): area.systemImage
        case .goToToday: "sun.max"
        case .newTask: "plus"
        case .newNote: "square.and.pencil"
        case .newProject: "folder"
        case .quickEntry: "bolt"
        case .dictate, .showTranscript: "mic"
        case .newEvent: "calendar.badge.plus"
        case .showSettings: "gearshape"
        case .search, .showShortcuts: "magnifyingglass"
        case .switchLayout: "rectangle.split.3x1"
        case .addFilter: "line.3.horizontal.decrease"
        case .displayOptions: "slider.horizontal.3"
        case .undo, .undoEntry, .restore: "arrow.uturn.backward"
        case .selectAll: "checkmark.circle"
        case .addSubtask: "arrow.turn.down.right"
        case .findTasks, .cleanUpText: "sparkles"
        case .saveView: "plus.rectangle.on.rectangle"
        case .saveViewChanges: "checkmark"
        case .resetView: "arrow.counterclockwise"
        case .pinView: "pin"
        case .editView: "pencil"
        case .duplicateView: "doc.on.doc"
        case .openTask: "arrow.up.left.and.arrow.down.right"
        case .peek: "eye"
        case .copyBranchName: "arrow.triangle.branch"
        case .moveToTrash, .deleteView, .deletePermanently, .emptyTrash, .deleteEvent: "trash"
        case .moveUp, .moveViewUp: "arrow.up"
        case .moveDown, .moveViewDown: "arrow.down"
        case .moveToTop: "arrow.up.to.line"
        case .moveToBottom: "arrow.down.to.line"
        case .showToday: "calendar.circle"
        case .showPrevious: "chevron.left"
        case .showNext: "chevron.right"
        case .showWeek, .showMonth, .changeEventDate: "calendar"
        default: "command"
        }
    }
}
