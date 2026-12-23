/// Opening the dialog for a new Task.
extension TaskActionsModel {
    /// Opens the dialog for a new Task, wherever the user is. In the Tracker it is filled in from the open view, and
    /// from the group whose `+` was used.
    public func startNewTask(in group: TaskGroup? = nil) {
        startNewTask(in: group.map { GroupPart($0) })
    }

    /// The same from the `+` of a group or of a part of one.
    public func startNewTask(in part: GroupPart?) {
        startNewTask(with: newTaskFields(in: part))
    }

    /// Opens the dialog when `launcher` has a request from outside the app, and takes the request. Nothing is filled
    /// in: the user does not see which view is open. A dialog that is open already stays, ready to write.
    public func startNewTask(ifRequestedBy launcher: NewTaskLauncher) {
        guard launcher.takePendingStart() else { return }
        if let newTask, !newTask.isClosed {
            newTask.openMenu = nil
            newTask.keepWriting()
        } else {
            newTask = nil
            openNewTask(.new())
        }
    }

    private func newTaskFields(in part: GroupPart?) -> TaskFields {
        guard navigator.selectedArea == .tracker else { return TaskFields() }
        if part == nil, case .epic(let id)? = navigator.path.last { return tracker.newTaskFields(inEpic: id) }
        return tracker.showsViewList ? TaskFields() : tracker.newTaskFields(in: part)
    }

    /// Opens the dialog with these values, as from a milestone on the page of an epic.
    public func startNewTask(with fields: TaskFields) { openNewTask(.new(fields)) }

    /// Opens a draft in the dialog, to finish it.
    public func open(_ draft: SavedDraft) { openNewTask(.draft(draft)) }

    private func openNewTask(_ start: NewTaskModel.Start) {
        guard newTask == nil, newTaskWindow?.newTask == nil else { return }
        palette.close()
        closeMenu()
        closeViewMenus()
        page?.openMenu = nil
        newTask = makeNewTask(start)
    }

    func makeNewTask(_ start: NewTaskModel.Start) -> NewTaskModel {
        NewTaskModel(start, commands: tracker.commands, unfinished: unfinishedTask)
    }
}
