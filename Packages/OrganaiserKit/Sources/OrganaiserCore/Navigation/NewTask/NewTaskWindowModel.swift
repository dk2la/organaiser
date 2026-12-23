import Observation

/// The dialog for a new Task in a window of its own, opened from any app by the global hotkey or the menu bar icon.
/// The app shows the window while there is a `newTask`.
///
/// There is one dialog at a time, because there is one unfinished text. In front of the main window the hotkey opens
/// the dialog there, filled in from the view, like `⌘N`. Over another app nothing is filled in: the user does not see
/// which view is open. A dialog left open in the main window moves over with its text.
@MainActor
@Observable
public final class NewTaskWindowModel {
    /// The open dialog; nil while it is closed.
    public var newTask: NewTaskModel? {
        get { current?.isClosed == true ? nil : current }
        set { current = newValue }
    }
    private var current: NewTaskModel?
    @ObservationIgnored private let actions: TaskActionsModel

    public init(actions: TaskActionsModel) {
        self.actions = actions
        actions.newTaskWindow = self
    }

    /// - Parameter isMainWindowInFront: whether the user is working in the main window.
    public func open(isMainWindowInFront: Bool = false) {
        guard newTask == nil else { return }
        if isMainWindowInFront {
            actions.startNewTask()
        } else if let open = actions.newTask, !open.isClosed {
            open.openMenu = nil
            actions.newTask = nil
            newTask = open
        } else {
            newTask = actions.makeNewTask(.new())
        }
    }
}
