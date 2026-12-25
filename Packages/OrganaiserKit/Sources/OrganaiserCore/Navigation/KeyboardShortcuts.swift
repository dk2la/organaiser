/// Everything the user can do from the Mac keyboard, with its title and shortcuts. This is the single list of
/// the app's shortcuts: menus, tooltips, the command palette and the shortcut sheet read it, and
/// `ShortcutMatcher` finds the action for a pressed key. A test checks that no two clash where both apply
/// and that none takes a standard Mac shortcut.
public enum AppAction: Hashable, Sendable {
    /// Switch to an Area (View menu).
    case showArea(Area)
    /// Create an item (File menu); opens the item's Area.
    case newTask
    case newNote
    case newEvent
    case newProject
    /// Write or dictate a Note, or an Event in the Calendar, over any screen (`QuickEntryModel`).
    case quickEntry
    case dictate
    /// Find any action, Task, Project or view (Go menu), also a Task by its Task key.
    case commandPalette
    /// The list of every shortcut (Help menu).
    case showShortcuts
    /// The settings of the app (application menu).
    case showSettings
    /// Open the Tracker's Today list.
    case goToToday
    /// Calendar navigation (Go menu), while the Calendar is shown.
    case showToday
    case showPrevious
    case showNext
    case showWeek
    case showMonth
    /// Capture screen buttons.
    case makeProposals
    case toggleRecording
    /// The highlighted change in the Activity log, and the highlighted item in Trash.
    case undoEntry
    case restore
    case deletePermanently
    case emptyTrash
    /// Move the highlight (see `TaskSelectionModel`).
    case highlightPrevious
    case highlightNext
    case highlightPreviousColumn
    case highlightNextColumn
    /// Select Tasks.
    case toggleSelection
    case extendSelection
    case extendSelectionUp
    case extendSelectionDown
    case selectAll
    /// Clears the selection; without one, goes back.
    case clearSelection
    /// Read a Task: open it, or look at it without leaving the list.
    case openTask
    case peek
    /// Change the selected Tasks, or the highlighted one.
    case changeStatus
    case setPriority
    case setEstimate
    case setLabels
    case setAgent
    case setDeadline
    case setPlannedDate
    case moveToProject
    case setEpic
    case setSprint
    case moveToTrash
    /// Copies the name of a git branch for the Task (`Task.branchName`).
    case copyBranchName
    /// Link the Tasks to another one (`TaskConnection`).
    case setParent
    case setBlockedBy
    case setBlocks
    case setRelated
    case setDuplicateOf
    /// Add a subtask to the Task, or in the dialog to the new one.
    case addSubtask
    /// The new-Task dialog: create the Task.
    case createTask
    /// Look for Tasks and Events in a Note, or add all that were found.
    case findTasks
    /// Change the place in the manual order.
    case moveUp
    case moveDown
    case moveToTop
    case moveToBottom
    /// The Tracker's screen: list or board, what it shows and how, and search.
    case switchLayout
    case addFilter
    case displayOptions
    case search
    /// Saved views: save the open one, and change it or the one pointed at in the sidebar.
    case saveView
    case saveViewChanges
    case resetView
    case pinView
    case editView
    case duplicateView
    case moveViewUp
    case moveViewDown
    case deleteView
    /// Undo the user's last Tracker change (`UndoLastChange`).
    case undo

    public static var allCases: [AppAction] {
        // In the order the palette and the shortcut list show them.
        [
            .newNote, .newEvent, .newTask, .newProject, .quickEntry, .dictate,
            .showArea(.notes), .showArea(.calendar), .showArea(.tracker), .goToToday, .showArea(.capture),
            .showArea(.activityLog), .showArea(.trash), .showShortcuts, .commandPalette,
            .showToday, .showPrevious, .showNext, .showWeek, .showMonth,
            .makeProposals, .toggleRecording, .undoEntry, .restore, .deletePermanently, .emptyTrash,
            .highlightPrevious, .highlightNext, .highlightPreviousColumn, .highlightNextColumn,
            .toggleSelection, .extendSelection, .extendSelectionUp, .extendSelectionDown, .selectAll,
            .clearSelection, .openTask, .peek,
            .changeStatus, .setPriority, .setEstimate, .setLabels, .setAgent, .setDeadline, .setPlannedDate,
            .moveToProject, .setEpic, .setSprint, .moveToTrash, .copyBranchName,
            .setParent, .setBlockedBy, .setBlocks, .setRelated, .setDuplicateOf, .addSubtask, .createTask, .findTasks,
            .moveUp, .moveDown, .moveToTop, .moveToBottom, .switchLayout, .addFilter, .displayOptions,
            .search,
            .saveView, .saveViewChanges, .resetView, .pinView, .editView, .duplicateView, .moveViewUp, .moveViewDown,
            .deleteView, .undo, .showSettings
        ]
    }

    /// The menu item or button title.
    public var title: String {
        switch self {
        case .showArea(let area): area.title
        case .newTask: "New Task"
        case .newNote: "New Note"
        case .newEvent: "New Event"
        case .newProject: "New Project"
        case .quickEntry: "Quick entry"
        case .dictate: "Dictate"
        case .commandPalette: "Command Palette…"
        case .showShortcuts: "Keyboard shortcuts"
        case .showSettings: "Settings…"
        case .goToToday: "Go to Today"
        case .showToday: "Today"
        case .showPrevious: "Previous"
        case .showNext: "Next"
        case .showWeek: "Show Week"
        case .showMonth: "Show Month"
        case .makeProposals: "Make Proposals"
        case .toggleRecording: "Record"
        case .undoEntry: "Undo This Change"
        case .restore: "Restore"
        case .deletePermanently: "Delete Permanently…"
        case .emptyTrash: "Empty Trash…"
        case .highlightPrevious: "Previous Item"
        case .highlightNext: "Next Item"
        case .highlightPreviousColumn: "Previous Column"
        case .highlightNextColumn: "Next Column"
        case .toggleSelection: "Select"
        case .extendSelection: "Extend Selection"
        case .extendSelectionUp: "Extend Selection Up"
        case .extendSelectionDown: "Extend Selection Down"
        case .selectAll: "Select All"
        case .clearSelection: "Clear Selection or Go Back"
        case .openTask: "Open"
        case .peek: "Peek"
        case .changeStatus: "Change Status…"
        case .setPriority: "Set Priority…"
        case .setEstimate: "Set Estimate…"
        case .setLabels: "Set Labels…"
        case .setAgent: "Set Agent…"
        case .setDeadline: "Set Deadline…"
        case .setPlannedDate: "Set Planned Date…"
        case .moveToProject: "Move to Project…"
        case .setEpic: "Set Epic…"
        case .setSprint: "Set Sprint…"
        case .moveToTrash: "Move to Trash"
        case .copyBranchName: "Copy Branch Name"
        case .setParent: "Set Parent Task…"
        case .setBlockedBy: "Mark as Blocked by…"
        case .setBlocks: "Mark as Blocking…"
        case .setRelated: "Mark as Related to…"
        case .setDuplicateOf: "Mark as Duplicate of…"
        case .addSubtask: "Add Subtask"
        case .createTask: "Create Task"
        case .findTasks: "Find Tasks and Events"
        case .moveUp: "Move Up"
        case .moveDown: "Move Down"
        case .moveToTop: "Move to Top"
        case .moveToBottom: "Move to Bottom"
        case .switchLayout: "Switch Between List and Board"
        case .addFilter: "Filter…"
        case .displayOptions: "Display Options"
        case .search: "Search"
        case .saveView: "Save as View"
        case .saveViewChanges: "Save Changes to View"
        case .resetView: "Reset View"
        case .pinView: "Pin to Sidebar"
        case .editView: "Edit Name and Icon…"
        case .duplicateView: "Duplicate View"
        case .moveViewUp: "Move View Up"
        case .moveViewDown: "Move View Down"
        case .deleteView: "Delete View"
        case .undo: "Undo"
        }
    }

    /// The ways to run the action from the keyboard, the main one first; none when it is only in menus and the palette.
    public var shortcuts: [ActionShortcut] {
        switch self {
        case .showArea(let area):
            let number = (Area.allCases.firstIndex(of: area) ?? 0) + 1
            let keys = ActionShortcut.anywhere(.character(Character(String(number))), [.command])
            return [keys] + (area.goToKey.map { [.outsideDialogs("g", then: $0)] } ?? [])
        case .newTask: return [.anywhere("n", [.command]), .whereNothingElseIsCreated("c")]
        case .newNote: return [.anywhere("n", [.shift, .command]), .on([.notes], "c")]
        case .newEvent: return [.anywhere("n", [.option, .command]), .on([.calendar], "c")]
        case .newProject: return []
        case .quickEntry: return [.outsideDialogs("q")]
        case .dictate: return [.outsideDialogs("q", [.shift])]
        case .commandPalette: return [.anywhere("k", [.command])]
        case .showShortcuts: return [.outsideDialogs("?")]
        case .showSettings: return [.anywhere(",", [.command])]
        case .goToToday: return [.outsideDialogs("g", then: "m")]
        case .showToday: return [.on([.calendar], "t", [.command]), .on([.calendar], "t")]
        case .showPrevious: return [.on([.calendar], .leftArrow, [.command]), .on([.calendar], "k")]
        case .showNext: return [.on([.calendar], .rightArrow, [.command]), .on([.calendar], "j")]
        case .showWeek: return [.on([.calendar], "w")]
        case .showMonth: return [.on([.calendar], "m")]
        case .makeProposals: return [.on([.capture], .return, [.command])]
        case .toggleRecording: return [.on([.capture], "r", [.command])]
        case .undoEntry: return [.on([.elsewhere], "u")]
        case .restore: return [.on([.elsewhere], "r")]
        case .deletePermanently: return [.on([.elsewhere], .delete, [.command])]
        case .emptyTrash: return []
        case .highlightPrevious: return [.items(.upArrow), .items("k")]
        case .highlightNext: return [.items(.downArrow), .items("j")]
        case .highlightPreviousColumn: return [.on([.board], .leftArrow)]
        case .highlightNextColumn: return [.on([.board], .rightArrow)]
        case .toggleSelection: return [.on([.list, .board, .notes], "x")]
        case .extendSelection: return [.overview("x", [.shift])]
        case .extendSelectionUp: return [.overview(.upArrow, [.shift])]
        case .extendSelectionDown: return [.overview(.downArrow, [.shift])]
        case .selectAll: return [.overview("a", [.command])]
        case .clearSelection: return [.on([.list, .board, .openTask, .trackerPage, .notes, .elsewhere], .escape)]
        case .openTask: return [.on([.list, .board, .notes], .return)]
        case .peek: return [.overview(.space)]
        case .changeStatus: return [.property("s")]
        case .setPriority: return [.property("p")]
        case .setEstimate: return [.property("e", [.shift])]
        case .setLabels: return [.property("l")]
        case .setAgent: return [.property("a")]
        case .setDeadline: return [.property("d", [.shift])]
        case .setPlannedDate: return [.property("d")]
        case .moveToProject: return [.on([.list, .board, .openTask, .dialog, .notes], "m", [.shift, .command])]
        case .setEpic: return [.property("p", [.shift])]
        case .setSprint: return [.property("c", [.shift])]
        case .moveToTrash:
            return [.on([.list, .board, .openTask, .notes], .delete, [.command])]
        case .copyBranchName: return [.tracker(".", [.shift, .command])]
        case .setParent: return [.tracker("p", [.shift, .command])]
        case .setBlockedBy: return [.tracker("m", then: "b")]
        case .setBlocks: return [.tracker("m", then: "x")]
        case .setRelated: return [.tracker("m", then: "r")]
        case .setDuplicateOf: return [.tracker("m", then: "m")]
        case .addSubtask: return [.property("o", [.shift, .command])]
        case .createTask: return [.on([.dialog], .return, [.command])]
        case .findTasks: return [.on([.notes], .return, [.command])]
        case .moveUp: return [.overview(.upArrow, [.option])]
        case .moveDown: return [.overview(.downArrow, [.option])]
        case .moveToTop: return [.overview(.upArrow, [.option, .shift])]
        case .moveToBottom: return [.overview(.downArrow, [.option, .shift])]
        case .switchLayout: return [.overview("b", [.command])]
        case .addFilter: return [.on([.list, .board, .notes], "f")]
        case .displayOptions: return [.overview("v", [.shift])]
        case .search: return [.trackerData("/")]
        case .saveView: return [.overview("v", [.option])]
        case .pinView: return [.overview("f", [.option])]
        case .saveViewChanges, .resetView, .editView, .duplicateView, .moveViewUp, .moveViewDown, .deleteView: return []
        case .undo: return [.trackerData("z", [.command])]
        }
    }
}

extension AppAction {
    /// The keys of every shortcut as the user reads them, the main one first, e.g. `⌘N` and `C`.
    public var readableKeys: [String] {
        shortcuts.map(\.keys.description)
    }

    /// What a button for the action says when the pointer rests on it, e.g. "Change Status (S)".
    public var tooltip: String {
        ([name] + readableKeys.prefix(1).map { "(\($0))" }).joined(separator: " ")
    }

    /// The title without the dots of a menu item that asks for more.
    public var name: String { title.hasSuffix("…") ? String(title.dropLast()) : title }

    /// The keys for a menu item or a button: those with Command. A single key such as `S` is left to
    /// `ShortcutMatcher`, which knows whether the user is typing.
    public var menuKeys: KeyCombination? {
        shortcuts.lazy.map(\.keys).first { $0.second == nil && $0.first.modifiers.contains(.command) }?.first
    }
}

extension AppAction {
    /// Whether its keys with Command belong to a menu item or a button, which runs it also while the user types.
    /// The keys of the other actions reach them through `TaskActionsModel` alone: a menu that lists such an action
    /// only shows them (`readableKeys`), or it would take `⌘⌫` and single letters from the text being typed.
    public var hasMenuItem: Bool {
        switch self {
        case .showArea, .newTask, .newNote, .newEvent, .newProject, .commandPalette, .showToday, .showPrevious,
             .showNext, .makeProposals, .toggleRecording, .switchLayout: true
        default: false
        }
    }

    /// Whether holding the key down runs it again and again. Anything else would happen many times by accident.
    var repeatsWhileHeld: Bool {
        switch self {
        case .highlightPrevious, .highlightNext, .highlightPreviousColumn, .highlightNextColumn,
             .extendSelectionUp, .extendSelectionDown, .moveUp, .moveDown: true
        default: false
        }
    }
}

private extension Area {
    /// The key after `G` that goes there.
    var goToKey: KeyCombination.Key? {
        switch self {
        case .notes: "n"
        case .calendar: "c"
        case .tracker: "t"
        case .capture, .activityLog, .trash: nil
        }
    }
}

extension ActionShortcut {
    fileprivate static func on(
        _ places: Set<ShortcutPlace>, _ key: KeyCombination.Key, _ modifiers: Set<KeyCombination.Modifier> = []
    ) -> ActionShortcut {
        ActionShortcut(KeySequence(KeyCombination(key, modifiers)), in: places)
    }

    fileprivate static func anywhere(
        _ key: KeyCombination.Key, _ modifiers: Set<KeyCombination.Modifier> = []
    ) -> ActionShortcut {
        on(Set(ShortcutPlace.allCases), key, modifiers)
    }

    /// Single keys and two-key shortcuts that work wherever the user is not typing.
    fileprivate static func outsideDialogs(
        _ first: KeyCombination.Key, _ modifiers: Set<KeyCombination.Modifier> = [],
        then second: KeyCombination.Key? = nil
    ) -> ActionShortcut {
        ActionShortcut(
            KeySequence(KeyCombination(first, modifiers), second.map { KeyCombination($0) }),
            in: Set(ShortcutPlace.allCases).subtracting([.dialog]))
    }

    /// On every screen that lists something to move through.
    fileprivate static func items(_ key: KeyCombination.Key) -> ActionShortcut {
        on([.list, .board, .notes, .elsewhere], key)
    }

    /// On every page of the Tracker and in Notes, which are kept and undone together.
    fileprivate static func trackerData(
        _ key: KeyCombination.Key, _ modifiers: Set<KeyCombination.Modifier> = []
    ) -> ActionShortcut {
        on([.list, .board, .openTask, .trackerPage, .notes], key, modifiers)
    }

    /// On the list and the board.
    fileprivate static func overview(
        _ key: KeyCombination.Key, _ modifiers: Set<KeyCombination.Modifier> = []
    ) -> ActionShortcut {
        on([.list, .board], key, modifiers)
    }

    /// On the list, the board and an open Task.
    fileprivate static func tracker(
        _ key: KeyCombination.Key, _ modifiers: Set<KeyCombination.Modifier> = []
    ) -> ActionShortcut {
        on([.list, .board, .openTask], key, modifiers)
    }

    /// On every screen but Notes and the Calendar, which create something else.
    fileprivate static func whereNothingElseIsCreated(_ key: KeyCombination.Key) -> ActionShortcut {
        on([.list, .board, .openTask, .trackerPage, .capture, .elsewhere], key)
    }

    /// Two keys, one after the other.
    fileprivate static func tracker(_ first: KeyCombination.Key, then second: KeyCombination.Key) -> ActionShortcut {
        ActionShortcut(KeySequence(KeyCombination(first), KeyCombination(second)), in: [.list, .board, .openTask])
    }

    /// Everywhere a property of a Task can be set, the dialog for a new Task included.
    fileprivate static func property(
        _ key: KeyCombination.Key, _ modifiers: Set<KeyCombination.Modifier> = []
    ) -> ActionShortcut {
        on([.list, .board, .openTask, .dialog], key, modifiers)
    }
}
