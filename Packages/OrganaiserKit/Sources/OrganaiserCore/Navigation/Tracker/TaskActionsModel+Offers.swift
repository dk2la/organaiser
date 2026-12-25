/// Which actions can be performed now, for whoever lists them: the command palette and the right-click menu.
///
/// A new action needs a place in one of the two: `taskActions(on:)` when it is for Tasks, `offers(_:)` otherwise. An
/// action that sets a property needs neither: `EditableProperty` brings it here with its values.
extension TaskActionsModel {
    /// The actions for Tasks, in the groups a menu shows: for the row the user pointed at (see `target(on:)`), or for
    /// what the keys act on now. An action for one Task is left out when there are several.
    public func taskActions(on row: Row? = nil) -> [[AppAction]] {
        guard row != nil || subject != nil else { return [] }
        let isOnPage = navigator.openTask != nil
        var groups: [[AppAction]] = []
        if !isOnPage, targetCount(on: row) == 1 { groups.append(isPeeking ? [.openTask] : [.openTask, .peek]) }
        groups.append(properties(on: row).map(\.action))
        // A subtask belongs to one Task; several can be linked to another one together.
        let isOne = isOnPage || targetCount(on: row) == 1
        groups.append(ActionGroup.connections.actions.filter { isOne || $0 != .addSubtask })
        if !isOnPage, !search.isSearching { groups.append(ActionGroup.order.actions) }
        groups.append([.copyBranchName])
        groups.append([.moveToTrash])
        return groups
    }

    private func properties(on row: Row?) -> [EditableProperty] {
        if row == nil, let page = activePage { return EditableProperty.allCases.filter(page.offers) }
        let task = row?.task ?? selection.highlight?.task ?? selection.target.first
        return task.map(properties) ?? []
    }

    private func targetCount(on row: Row?) -> Int {
        guard selection.hasSelection, row.map({ selection.isSelected($0.task) }) ?? true else { return 1 }
        return selection.selectedCount
    }

    /// The actions that have nothing to do with the Tracker's Tasks.
    func performInApp(_ action: AppAction) -> Bool {
        switch action {
        case .commandPalette:
            closeViewMenus()
            palette.toggle()
        case .showShortcuts: showShortcuts()
        case .showSettings: navigator.open(settings: navigator.settingsPage ?? .hotkeys)
        case .showArea(let area): show(area)
        case .newNote: navigator.perform(.newNote)
        case .newEvent:
            navigator.showStart(of: .calendar)
            quickEntry.open()
        case .newProject: startNewProject()
        case .quickEntry: quickEntry.open()
        case .dictate: quickEntry.open(dictating: true)
        default: return false
        }
        return true
    }

    /// Goes to the Area as the user left it, and from there to its own screen. All Notes show again then.
    private func show(_ area: Area) {
        if navigator.selectedArea == area { navigator.showStart(of: area) } else { navigator.show(area) }
        if area == .notes { navigator.noteProject = nil }
    }

    /// Whether an action that is not for Tasks can be performed now.
    func offers(_ action: AppAction) -> Bool {
        switch action {
        case .showArea, .goToToday, .newTask, .newNote, .newEvent, .newProject, .quickEntry, .search, .undo,
             .showShortcuts, .showSettings: true
        case .dictate: quickEntry.canDictate
        // `ScreenActions` has them.
        case .showToday, .showPrevious, .showNext, .showWeek, .showMonth, .changeEventDate, .deleteEvent, .findTasks,
             .showTranscript, .cleanUpText, .undoEntry, .restore, .deletePermanently, .emptyTrash: false
        case .switchLayout, .addFilter, .displayOptions: isShowingView && !search.isSearching
        case .saveView, .saveViewChanges, .resetView, .pinView, .editView, .duplicateView, .moveViewUp, .moveViewDown,
             .deleteView: isShowingView && openViewActions.contains { $0.contains(action) }
        case .selectAll: isShowingView && selection.groups.contains { !$0.tasks.isEmpty }
        // For Tasks: `taskActions(on:)` has them.
        case .openTask, .peek, .changeStatus, .setPriority, .setEstimate, .setLabels, .setAgent, .setDeadline,
             .setPlannedDate, .moveToProject, .setEpic, .setSprint, .copyBranchName, .moveToTrash, .moveUp,
             .moveDown, .moveToTop, .moveToBottom, .addSubtask, .setParent, .setBlockedBy, .setBlocks, .setRelated,
             .setDuplicateOf: false
        // They make sense only as keys.
        case .commandPalette, .highlightPrevious, .highlightNext, .highlightPreviousColumn, .highlightNextColumn,
             .toggleSelection, .extendSelection, .extendSelectionUp, .extendSelectionDown, .clearSelection: false
        // Buttons of a screen or a dialog, which `perform` does not reach.
        case .makeProposals, .toggleRecording, .createTask: false
        }
    }

    /// Whether the shortcuts of `action` work where the user is, for the menu bar.
    public func isForHere(_ action: AppAction) -> Bool {
        action.shortcuts.contains { $0.places.contains(keyPlace) }
    }

    /// Whether the list or the board is on the screen with nothing over it but a peek.
    private var isShowingView: Bool { [.list, .board].contains(keyPlace) }

    /// What the actions for Tasks are for.
    enum Subject: Hashable {
        /// The open or the highlighted Task.
        case task(Task.ID)
        /// The selected Tasks, whichever are still there.
        case selection
    }

    /// nil when there is no Task to act on.
    var subject: Subject? {
        if let open = navigator.openTask { return activePage == nil ? nil : .task(open) }
        guard isShowingView else { return nil }
        return selection.hasSelection ? .selection : selection.highlight.map { .task($0.task) }
    }

    /// The Tasks of `subject` in a few words: "ORG-12 Fix the login" or "3 Tasks".
    var subjectName: String? {
        switch subject {
        case .selection: selection.selectedCount == 1 ? "1 Task" : "\(selection.selectedCount) Tasks"
        case .task(let id): (activePage?.details?.task ?? task(id)).map { "\($0.key) \($0.title)" }
        case nil: nil
        }
    }
}
