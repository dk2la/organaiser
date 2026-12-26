import Observation

/// Work on Tasks with the keyboard and the mouse, without any UI: the highlight and the selection of the open list
/// or board, the property menu, peeking at a Task, the dialog for a new one, and every action of `AppAction` that
/// applies to Tasks. The actions act on the selected Tasks, or else on the highlighted one; on the page of a Task
/// they act on that Task.
///
/// Changes run one after the other, each on what the one before left, so quick key presses are not lost.
@MainActor
@Observable
public final class TaskActionsModel {
    public typealias Row = TaskSelectionModel.Row

    /// A property menu open over the list or board.
    public struct OpenMenu {
        let purpose: Purpose
        /// The Tasks it changes, as they were when it opened.
        let tasks: [Task]
        /// The row it opens next to.
        public let row: Row
        public let content: PropertyMenuModel
    }

    /// What to scroll to so that the highlighted Task is well in sight.
    public enum RevealTarget: Hashable, Sendable {
        case row(Row)
        /// The start of the list or column, with what stands above the first Task.
        case start
    }

    private struct GroupsOfView {
        let groups: [TaskGroup]
        let lanes: [TaskGroup]
        let shown: [TaskGroupRows]
    }

    /// One request to scroll to the highlighted Task.
    public struct Reveal: Hashable, Sendable {
        /// The section or column the highlighted Task is in.
        public let group: TaskGroupRows.ID
        public let target: RevealTarget
        /// Tells two requests to scroll to the same place apart.
        let number: Int
    }

    public let tracker: TrackerModel
    public let selection = TaskSelectionModel()
    public internal(set) var menu: OpenMenu?
    /// See `filterMenu`.
    var openedFilterMenu: FilterMenuModel?
    public var isShowingDisplayOptions = false
    /// Whether the highlighted Task shows over the list.
    var isPeeking = false
    /// What the open list or board shows about the drop that would happen now; nil while nothing is dragged over it.
    public internal(set) var dropMark: DropMark?
    /// The message at the bottom of the window: why an action did nothing, or what it did.
    public let toasts = ToastModel()
    /// What `⌘Z` takes back in the Calendar.
    public let eventHistory = EventHistory()
    /// The text of that message.
    public var notice: String? {
        get { toasts.toast?.text }
        set { if let newValue { toasts.show(newValue) } else { toasts.close() } }
    }
    /// The dialog for a new Task over the whole window; nil while it is closed. While it is
    /// open every key is for it.
    public var newTask: NewTaskModel?
    /// Changes when the keyboard moved the highlight. The mouse never scrolls the list under itself.
    public private(set) var reveal: Reveal?
    /// Whether the list of all shortcuts shows.
    public internal(set) var isShowingShortcuts = false
    /// The dialog for a new Project; nil while it is closed.
    public internal(set) var newProject: NewProjectModel?
    /// The dialog for the name and the icon of a Saved view; nil while it is closed.
    public var savedViewEditor: SavedViewEditorModel?
    /// Finds and runs these actions, and opens Tasks and views.
    @ObservationIgnored public private(set) lazy var palette = CommandPaletteModel(actions: self)
    /// Writes and dictates Notes from every screen.
    @ObservationIgnored public private(set) lazy var quickEntry = QuickEntryModel(actions: self, tools: quickEntryTools)
    /// Dictates Notes over other apps.
    @ObservationIgnored public private(set) lazy var dictationPanel = DictationPanelModel(
        actions: self, tools: quickEntryTools)
    /// The page of the open Task or of the one shown by a peek; the page sets it.
    @ObservationIgnored public weak var page: TaskPageModel?
    /// The screen of another Area that was shown last; it sets itself.
    @ObservationIgnored public weak var screen: (any ScreenActions)?
    /// The dialog for a new Task over other apps. While it is open there is none here.
    @ObservationIgnored weak var newTaskWindow: NewTaskWindowModel?

    /// Where this device keeps Comments that are written but not sent.
    @ObservationIgnored public let commentDrafts: any CommentDraftStore
    /// Puts a text on the clipboard; the app sets it.
    @ObservationIgnored public var copy: @MainActor (String) -> Void = { _ in }

    /// Whether a property menu was asked for and is not there yet: what is typed meanwhile was meant for it.
    @ObservationIgnored var isOpeningMenu = false
    /// The Tasks dragged last. macOS does not say when a drag ends without a drop, so they may stay here.
    @ObservationIgnored var drag: TaskDrag?
    /// Where the pointer drags them now.
    @ObservationIgnored var dropArea: DropArea?
    @ObservationIgnored var isInLowerHalf = false
    @ObservationIgnored var matcher = ShortcutMatcher()
    @ObservationIgnored let unfinishedTask: any UnfinishedTaskStore
    @ObservationIgnored private let quickEntryTools: QuickEntryTools
    @ObservationIgnored private var lastChange: _Concurrency.Task<Void, Never>?
    @ObservationIgnored private var lastRevealed = 0
    /// What `shownGroups` was made from last.
    @ObservationIgnored private var groupsOfView: GroupsOfView?
    @ObservationIgnored private var shownView: TrackerViewID?

    /// `unfinishedTask` keeps the text left in the dialog for a new Task on this device, and `commentDrafts` unsent
    /// Comments; the defaults forget them when the app quits.
    public init(
        tracker: TrackerModel, unfinishedTask: any UnfinishedTaskStore = InMemoryUnfinishedTaskStore(),
        commentDrafts: any CommentDraftStore = InMemoryCommentDraftStore(),
        quickEntry: QuickEntryTools = QuickEntryTools()
    ) {
        quickEntryTools = quickEntry
        self.commentDrafts = commentDrafts
        self.tracker = tracker
        self.unfinishedTask = unfinishedTask
    }

    var navigator: AppNavigator { tracker.navigator }
    var search: TaskSearchModel { tracker.search }

    // MARK: What is shown

    /// The Tasks on the screen: the groups of the view, or what the search found.
    public var shownGroups: [TaskGroupRows] {
        guard !search.isSearching else {
            return [TaskGroupRows(id: Self.searchGroup, tasks: search.results.map(\.id))]
        }
        let (groups, lanes) = (tracker.groups, tracker.lanes ?? [])
        // Every key asks for them. Comparing is quick: mostly they are the very same.
        if let known = groupsOfView, known.groups == groups, known.lanes == lanes { return known.shown }
        let shown = groups.flatMap { group in
            group.parts.map { part in
                TaskGroupRows(
                    id: part.id, column: group.id, lane: lanes.firstIndex { $0.id == part.subgroup?.id } ?? 0,
                    tasks: part.tasks.map(\.id))
            }
        }
        groupsOfView = GroupsOfView(groups: groups, lanes: lanes, shown: shown)
        return shown
    }

    /// The one group of the search results.
    public nonisolated static let searchGroup = "Search"

    /// Takes over what is on the screen. Call it when `shownGroups` or the layout changes.
    public func update() {
        if shownView != tracker.view {
            shownView = tracker.view
            selection.show([], as: .list)  // Another view starts without a highlight and a selection.
            closeViewMenus()
        }
        if search.isSearching, filterMenu != nil || isShowingDisplayOptions { closeViewMenus() }
        // Until the other layout has its Tasks the selection waits for them.
        guard search.isSearching || tracker.result != nil else { return }
        let (groups, layout) = (shownGroups, search.isSearching ? .list : tracker.place.layout)
        if groups != selection.groups || layout != selection.layout { selection.show(groups, as: layout) }
        if selection.highlight == nil { isPeeking = false }
        if let row = menu?.row, !isShown(row) { menu = nil }
    }

    private func isShown(_ row: Row) -> Bool {
        selection.groups.contains { $0.id == row.group && $0.tasks.contains(row.task) }
    }

    /// The Task that shows over the list while the user peeks.
    public var peekedTask: Task.ID? { isPeeking ? selection.highlight?.task : nil }

    /// The Task whose page the user sees, as a whole page or a peek.
    public var shownPage: Task.ID? { navigator.openTask ?? peekedTask }

    /// The page that takes the actions in place of the list: that of the open Task, or of the one the user peeks at
    /// unless several Tasks are selected.
    var activePage: TaskPageModel? {
        let shown = navigator.openTask ?? (selection.hasSelection ? nil : peekedTask)
        return page?.taskID == shown && page?.state == .shown ? page : nil
    }

    /// Scrolls to the highlight after it moved up or down, with some rows beyond it, so that the user sees where
    /// it goes next. Above that is also what the header of a group covers.
    func revealHighlight(_ direction: TaskSelectionModel.Direction) {
        guard let highlight = selection.highlight else { return }
        let shown = selection.groups.first { $0.id == highlight.group }
        let column = shown?.column ?? highlight.group
        // The first Task of a column can be in a swimlane far below the start of the board.
        let isAtStart = selection.layout == .list || shown?.lane == 0
        let rows = selection.rows(aroundHighlight: -2, 1)
        guard rows.count == 4 else { return }
        let target: RevealTarget = switch direction {
        case .up: rows[0].map(RevealTarget.row) ?? (isAtStart ? .start : .row(highlight))
        case .down: .row(rows[3] ?? highlight)
        case .left, .right: rows[1] == nil && isAtStart ? .start : .row(highlight)
        }
        reveal = Reveal(group: column, target: target, number: (reveal?.number ?? 0) + 1)
    }

    /// Where to scroll, once for each `reveal`. A column of the board that was out of sight asks as it appears.
    /// - Parameter column: nil for the list.
    public func takeReveal(in column: TaskGroupRows.ID? = nil) -> RevealTarget? {
        guard let reveal, reveal.number > lastRevealed, column == nil || column == reveal.group else { return nil }
        lastRevealed = reveal.number
        return reveal.target
    }

    // MARK: Running actions

    /// Carries out `action` where the user is. Without `row` it is for the selected or the highlighted Tasks; with
    /// it, as from the menu of a row, for the selection only when that row is part of it. False when the action is
    /// not for here.
    @discardableResult
    public func perform(_ action: AppAction, on row: Row? = nil) -> Bool {
        update()
        // Another menu than that of the panel was used, e.g. with ⌘N.
        if ![.commandPalette, .clearSelection, .undo, .quickEntry, .dictate].contains(action) { closeOverlay() }
        // Escape is for the panel over the screen.
        if row == nil, overlay == nil, let screen = shownScreen, screen.perform(action) { return true }
        if row == nil, isInOtherArea, action.isForTrackerItems { return false }
        // The Calendar has its own; what it leaves alone is not for the Tracker behind it.
        if keyPlace == .calendar, overlay == nil, action == .undo || action == .clearSelection { return false }
        if let property = EditableProperty.allCases.first(where: { $0.action == action }) {
            return openMenu(for: property, on: row)
        }
        if action == .clearSelection { return leave() }
        return performOnSelection(action) || performOnTasks(action, row: row) || performOnView(action)
            || performOnOpenView(action) || performInApp(action)
    }

    /// The actions that change only what is highlighted and selected.
    private func performOnSelection(_ action: AppAction) -> Bool {
        switch action {
        case .highlightPrevious: moveHighlight(.up)
        case .highlightNext: moveHighlight(.down)
        case .highlightPreviousColumn: moveHighlight(.left)
        case .highlightNextColumn: moveHighlight(.right)
        case .toggleSelection: selection.toggleSelection()
        case .extendSelection: selection.extendSelection()
        case .extendSelectionUp: extendSelection(.up)
        case .extendSelectionDown: extendSelection(.down)
        case .selectAll: selection.selectAll()
        default: return false
        }
        return true
    }

    /// The actions for the highlighted or the selected Tasks.
    private func performOnTasks(_ action: AppAction, row: Row?) -> Bool {
        switch action {
        case .openTask: open(row ?? selection.highlight)
        case .peek:
            if let row { selection.highlight(row.task, in: row.group) }
            isPeeking = !isPeeking && selection.highlight != nil
        case .moveToTrash: moveToTrash(on: row)
        case .copyBranchName: copyBranchName(on: row)
        case .moveUp, .moveDown, .moveToTop, .moveToBottom: move(action, on: row)
        default: return performOnConnections(action, row: row)
        }
        return true
    }

    /// The actions that do not depend on a Task.
    private func performOnView(_ action: AppAction) -> Bool {
        switch action {
        case .newTask: startNewTask()
        case .search: navigator.perform(.searchTasks)
        case .goToToday:
            tracker.open(.today)
            navigator.show(.tracker)
        case .switchLayout, .addFilter, .displayOptions: return performOnOverview(action)
        case .undo: if !undoToast() { undo() }
        default: return false
        }
        return true
    }

    /// The actions that arrange the list or board. Not behind a page or the dialog, where the user would not see it.
    private func performOnOverview(_ action: AppAction) -> Bool {
        guard isInOverview, newTask == nil else { return false }
        switch action {
        case .switchLayout: if !search.isSearching { tracker.switchLayout() }
        case .addFilter: openFilterMenu()
        default: toggleDisplayOptions()
        }
        return true
    }

    func moveHighlight(_ direction: TaskSelectionModel.Direction) {
        selection.moveHighlight(direction)
        revealHighlight(direction)
    }

    private func extendSelection(_ direction: TaskSelectionModel.Direction) {
        selection.extendSelection(direction)
        revealHighlight(direction)
    }

    func open(_ row: Row?) {
        guard let row else { return }
        selection.highlight(row.task, in: row.group)
        isPeeking = false
        menu = nil
        navigator.open(task: row.task)
    }

    /// Escape: closes what is open last, then clears the selection, then goes back.
    private func leave() -> Bool {
        if palette.isOpen {
            palette.goBack()
        } else if overlay != nil {
            closeOverlay()
        } else if menu != nil || isOpeningMenu {
            closeMenu()
        } else if filterMenu != nil || isShowingDisplayOptions {
            closeViewMenus()
        } else if let page = activePage, page.openMenu != nil {
            page.openMenu = nil
        } else if !navigator.path.isEmpty {
            navigator.goBack()
        } else if isPeeking {
            isPeeking = false
        } else if selection.clearSelection() {
            return true
        } else if search.isSearching {
            search.text = ""
        } else {
            return false
        }
        return true
    }
}

// MARK: Changes

extension TaskActionsModel {
    /// Runs `change` after the ones before it, on what they left.
    func enqueue(_ change: @escaping @MainActor () async -> Void) {
        let last = lastChange
        lastChange = _Concurrency.Task {
            await last?.value
            await change()
        }
    }

    /// Waits until every change is done and shown.
    public func settle() async { await lastChange?.value }

    /// Runs a command and shows its result. From then on `⌘Z` is about this change: a message that offers to undo an
    /// earlier one goes away.
    /// - Returns: false when it changed nothing.
    @discardableResult
    func run(_ command: some Command) async -> Bool {
        if toasts.toast?.canUndo == true { toasts.close() }
        let succeeded = await tracker.run(command)
        await showChanges()
        return succeeded
    }

    private func showChanges() async {
        if search.isSearching { await search.search() }
        update()
    }

    private func moveToTrash(on row: Row?) {
        if let page = activePage {
            enqueue { [self] in
                let isMoved = await page.moveToTrash()
                if isMoved { navigator.close(task: page.taskID) }
                await tracker.refresh()
                await showChanges()
                if isMoved { await showMovedToTrash(count: 1) }
            }
            return
        }
        guard navigator.openTask == nil else { return }
        let tasks = target(on: row)
        guard !tasks.isEmpty else { return }
        enqueue { [self] in
            if await run(DeleteTasks(tasks.map(\.uuidString))) { await showMovedToTrash(count: tasks.count) }
        }
    }

    /// ⌘Z. In another Area it never touches the Tasks, which the user does not see there.
    private func undo() {
        let isInOtherArea = isInOtherArea
        enqueue { [self] in
            do {
                if isInOtherArea, try await !tracker.commands.execute(IsLastOwnChangeInNotes(), as: .user) {
                    return toasts.show("There is no change of a Note to undo.")
                }
                let undone = try await tracker.commands.execute(UndoLastChange(), as: .user)
                notice = "Undone: \(undone.summary)"
            } catch {
                notice = error.localizedDescription
            }
            await tracker.refresh()
            await showChanges()
        }
    }
}
