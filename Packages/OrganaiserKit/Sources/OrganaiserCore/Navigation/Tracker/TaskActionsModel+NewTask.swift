/// Opening the dialog for a new Task.
extension TaskActionsModel {
    /// Opens the dialog for a new Task, wherever the user is. In the Tracker it is filled in from the open view, and
    /// from the group whose `+` was used.
    public func startNewTask(in group: TaskGroup? = nil) {
        startNewTask(in: group.map { GroupPart($0) })
    }

    /// The same from the `+` of a group or of a part of one.
    public func startNewTask(in part: GroupPart?) {
        let showsView = navigator.selectedArea == .tracker && !tracker.showsViewList
        startNewTask(with: showsView ? tracker.newTaskFields(in: part) : TaskFields())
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

    func startNewTask(with fields: TaskFields) { openNewTask(.new(fields)) }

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
