/// Whether `UndoLastChange` would undo something that was done on the Notes screen: the change of a Note, or what was
/// added from the text of one, which a Capture keeps.
struct IsLastOwnChangeInNotes: Query {
    static let name = "is_last_own_change_in_notes"

    func execute(in context: inout CommandContext) async throws(CommandError) -> Bool {
        guard let last = context.ownChanges.last,
              let entry = context.state.activityLog.last(where: { $0.id == last }) else { return false }
        return entry.changes.contains { change in
            switch change.after ?? change.before {
            case .note, .capture: true
            default: false
            }
        }
    }
}

/// The panels over the whole window. They share one place, so only one is open at a time.
extension TaskActionsModel {
    public enum Overlay: Hashable, Sendable {
        case palette
        case quickEntry
        case newProject
        case shortcuts
    }

    public var overlay: Overlay? {
        if palette.isOpen { return .palette }
        if quickEntry.isOpen { return .quickEntry }
        if newProject != nil { return .newProject }
        return isShowingShortcuts ? .shortcuts : nil
    }

    /// A click beside the panel, or Escape. What was said in quick entry until then is saved.
    public func closeOverlay() {
        palette.close()
        quickEntry.close()
        newProject = nil
        isShowingShortcuts = false
    }

    /// Makes room for a panel. False when the dialog for a new Task stands over everything.
    func clearForOverlay() -> Bool {
        guard newTask == nil else { return false }
        update()
        closeOverlay()
        closeMenu()
        closeViewMenus()
        activePage?.openMenu = nil
        return true
    }

    func showShortcuts() {
        if clearForOverlay() { isShowingShortcuts = true }
    }

    /// Opens the dialog for a new Project.
    public func startNewProject() {
        if clearForOverlay() { newProject = NewProjectModel(actions: self) }
    }

    /// The Project whose Notes or Tasks the user looks at.
    var openProject: Project.ID? {
        switch navigator.selectedArea {
        case .notes: navigator.noteProject
        case .tracker: if case .project(let id) = tracker.view, !tracker.showsViewList { id } else { nil }
        default: nil
        }
    }

    /// Shows a Project in the Tracker, wherever the user is.
    public func showProject(_ id: Project.ID) {
        tracker.open(.project(id))
        tracker.showsViewList = false
        navigator.show(.tracker)
    }

    // MARK: Messages

    /// Runs what the message in sight offers to undo. False when it offers nothing.
    @discardableResult
    public func undoToast() -> Bool {
        guard let undo = toasts.takeUndo() else { return false }
        enqueue(undo)
        return true
    }

    /// Tells about a change of the user; Undo takes back its entry of the Activity log.
    func showToast(_ text: String, undoing entry: ActivityEntry.ID?) {
        guard let entry else { return toasts.show(text) }
        toasts.show(text) { [self] in await undoChange(entry) }
    }

    /// Tells that this many Tasks went to Trash, with Undo.
    func showMovedToTrash(count: Int) async {
        let entry = await latestEntry { [DeleteTask.name, DeleteTasks.name].contains($0.commandName) }
        showToast(count == 1 ? "Task moved to Trash" : "\(count) Tasks moved to Trash", undoing: entry)
    }

    /// Undoes the change of this entry of the Activity log, and says so when that is no longer possible.
    func undoChange(_ entry: ActivityEntry.ID) async {
        _ = eventHistory.take(entry)
        do {
            try await tracker.commands.execute(UndoChange(entryID: entry), as: .user)
        } catch {
            toasts.show(error.localizedDescription)
        }
        await tracker.refresh()
        if let project = navigator.noteProject, !tracker.projects.contains(where: { $0.id == project }) {
            navigator.noteProject = nil  // Its creation was undone.
        }
        update()
    }

    /// The user's latest change that `matches`, for the Undo of its message.
    func latestEntry(where matches: (ActivityEntry) -> Bool) async -> ActivityEntry.ID? {
        let entries = try? await tracker.commands.execute(ListActivityLog(actor: .user), as: .user)
        return entries?.first(where: matches)?.id
    }
}
