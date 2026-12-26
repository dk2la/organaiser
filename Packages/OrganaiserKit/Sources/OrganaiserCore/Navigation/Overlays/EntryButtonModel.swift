import Observation

/// The one button at the bottom of the iPhone, without any UI. A tap writes: a Task in the Tracker, anything else in
/// quick entry. Holding it dictates a Note on every tab, until the user lets go.
@MainActor
@Observable
public final class EntryButtonModel {
    /// Whether a finger is on it.
    public private(set) var isPressed = false

    @ObservationIgnored private let actions: TaskActionsModel
    @ObservationIgnored private let holdTime: Duration
    /// Tells a hold from a tap.
    @ObservationIgnored private var waiting: _Concurrency.Task<Void, Never>?

    /// - Parameter holdTime: how long a press has to last to be a hold.
    public init(actions: TaskActionsModel, holdTime: Duration = .milliseconds(350)) {
        self.actions = actions
        self.holdTime = holdTime
    }

    /// What a tap does.
    public var tapAction: AppAction { actions.navigator.selectedArea == .tracker ? .newTask : .quickEntry }

    /// Whether it dictates while it is held.
    public var isHeld: Bool { actions.quickEntry.isHeld }

    // MARK: The finger

    /// The finger is down, or moved. One that leaves the button before it is a hold does nothing, as when the user
    /// scrolls from there; during a hold it may wander.
    public func press(isInside: Bool = true) {
        if !isPressed {
            isPressed = true
            waiting = _Concurrency.Task { [weak self, holdTime] in
                try? await _Concurrency.Task.sleep(for: holdTime)
                if !_Concurrency.Task.isCancelled { self?.hold() }
            }
        }
        if !isInside { stopWaiting() }
    }

    private func hold() {
        waiting = nil
        actions.quickEntry.hold()
    }

    private func stopWaiting() {
        waiting?.cancel()
        waiting = nil
    }

    /// The finger is lifted. Before the press was a hold, that is a tap.
    public func release() {
        let isTap = isPressed && waiting != nil
        cancel()
        if isTap { tap() }
    }

    /// The system took the finger, as for a question over the screen. What was said until then is saved.
    public func cancel() {
        guard isPressed else { return }
        isPressed = false
        stopWaiting()
        actions.quickEntry.letGo()
    }

    /// Waits until a press is a hold.
    func settle() async { await waiting?.value }

    // MARK: Without holding

    public func tap() {
        switch tapAction {
        case .newTask: actions.startNewTask(in: actions.tracker.shownColumnForNewTask)
        default: actions.quickEntry.open()
        }
    }

    /// The same as holding, for those who cannot: it records until the user ends it in the panel.
    public func dictate() { actions.quickEntry.dictateNote() }
}

extension TaskActionsModel {
    /// Dictates a Note when `launcher` has a request from outside the app, and takes the request: Siri, the Action
    /// Button, a widget and Control Center do the same as holding the button. One that goes on is not disturbed.
    ///
    /// The dialog for a new Task would cover it and closes; its text stays on this device. While that asks what to do
    /// with a text, the request waits for the answer.
    public func startDictation(ifRequestedBy launcher: Launcher) {
        guard launcher.hasPendingStart else { return }
        if let dialog = newTask, !dialog.isAskingToSaveDraft { dialog.leave() }
        if newTask?.isClosed == true { newTask = nil }
        guard newTask == nil, launcher.takePendingStart() else { return }
        quickEntry.dictateNote()
    }
}
