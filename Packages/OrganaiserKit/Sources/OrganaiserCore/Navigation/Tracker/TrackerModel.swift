import Observation

/// What the Tracker shows, without any UI: the open view with its options, its Tasks and how far each view
/// is scrolled. It lives as long as the app, so switching to another Area or app and back keeps the
/// place; a fresh start opens Today.
///
/// The screen calls `refresh()` when `request` changes and runs `followUpdates()` while it is there. Every change
/// goes through the command layer.
@MainActor
@Observable
public final class TrackerModel {
    public let commands: CommandLayer
    /// Where the user is in the app; it opens the Tasks.
    public let navigator: AppNavigator
    /// The search, whose results take the place of the view.
    public let search: TaskSearchModel

    public private(set) var view: TrackerViewID = .today
    /// The filter and display options of the open view, its layout among them.
    public private(set) var options: ViewOptionsModel
    /// Whether the list of views takes the place of the open one, as on the iPhone after going back from it.
    public var showsViewList = false
    /// Every Project, for the sidebar.
    public private(set) var projects: [Project] = []
    /// The epics of all Projects, closed ones too. The sidebar shows epics only for a Project that has one.
    public private(set) var epics: [EpicSummary] = []
    /// The current and the upcoming sprints of all Projects that use them, by Project and number.
    public private(set) var sprints: [Sprint] = []
    /// The Saved views, the pinned ones first (see TrackerModel+SavedViews.swift).
    public internal(set) var savedViews: [SavedView] = []
    /// What the user changed in Saved views and has not saved.
    var unsavedChanges: [SavedView.ID: UnsavedViewChanges] {
        didSet { if unsavedChanges != oldValue { unsavedViewStore.save(unsavedChanges) } }
    }
    /// How many Tasks the Today list has; nil until it is known.
    public private(set) var todayCount: Int?
    /// The last command error, shown until the next change or until the user closes it.
    public var errorMessage: String?

    /// The latest Tasks of each place shown so far, so going back to one shows it at once.
    private var results: [TrackerPlace: ViewResult] = [:]
    /// The column each board shows where only one fits on the screen.
    private var shownColumns: [TrackerViewID: TaskGroup.ID] = [:]
    @ObservationIgnored private var optionsOfViews: [TrackerViewID: ViewOptionsModel] = [:]
    @ObservationIgnored private var scrollOffsets: [ScrollArea: Double] = [:]

    @ObservationIgnored private let unsavedViewStore: any UnsavedViewStore

    /// `unsavedViews` keeps the unsaved changes to Saved views on this device; the default forgets them when the app
    /// quits.
    public init(
        commands: CommandLayer, navigator: AppNavigator = AppNavigator(selectedArea: .tracker),
        unsavedViews: any UnsavedViewStore = InMemoryUnsavedViewStore()
    ) {
        self.commands = commands
        self.navigator = navigator
        unsavedViewStore = unsavedViews
        unsavedChanges = unsavedViews.load()
        search = TaskSearchModel(commands: commands)
        options = ViewOptionsModel(
            commands: commands, base: TrackerViewID.today.base, settings: TrackerViewID.today.settings)
        optionsOfViews[.today] = options
    }

    // MARK: The place

    /// The view and layout on the screen.
    public var place: TrackerPlace { TrackerPlace(view: view, layout: options.layout) }

    /// Opens a view, with the options and at the scroll position it was left in. Closes the open Task and the search.
    public func open(_ view: TrackerViewID) {
        show(view)
        navigator.closeScreens(over: .tracker)
        search.text = ""
    }

    /// Shows a view below whatever is open over it.
    func show(_ view: TrackerViewID) {
        let options = optionsOfViews[view] ?? newOptions(of: view)
        optionsOfViews[view] = options
        self.view = view
        self.options = options
    }

    /// Shows the same Tasks as a board instead of a list, or the other way round.
    public func switchLayout() {
        options.setLayout(options.layout == .list ? .board : .list)
    }

    /// How far a part of the place was scrolled when it was last on the screen: the whole view, or one column.
    public func scrollOffset(ofColumn column: TaskGroup.ID? = nil) -> Double {
        scrollOffsets[ScrollArea(place: place, column: column)] ?? 0
    }

    /// Remembers how far a part of `place` is scrolled. The place is given because a view can report its last
    /// position after another one was opened.
    public func rememberScroll(_ offset: Double, of place: TrackerPlace, column: TaskGroup.ID? = nil) {
        scrollOffsets[ScrollArea(place: place, column: column)] = offset
    }

    private struct ScrollArea: Hashable {
        let place: TrackerPlace
        let column: TaskGroup.ID?
    }

    private func newOptions(of view: TrackerViewID) -> ViewOptionsModel {
        guard case .saved(let id) = view else {
            return ViewOptionsModel(commands: commands, base: view.base, settings: view.settings)
        }
        let options = ViewOptionsModel(commands: commands, settings: settings(ofSavedView: id))
        options.onChange = { [weak self] in self?.noteSettings($0, ofSavedView: id) }
        return options
    }

    /// The options of a view that was opened before.
    func openedOptions(of view: TrackerViewID) -> ViewOptionsModel? { optionsOfViews[view] }

    /// Gives `view`, which shows the same as `place`, its Tasks and scroll positions.
    func copyPlace(_ place: TrackerPlace, to view: TrackerViewID) {
        let new = TrackerPlace(view: view, layout: place.layout)
        results[new] = results[place]
        for (area, offset) in scrollOffsets where area.place == place {
            scrollOffsets[ScrollArea(place: new, column: area.column)] = offset
        }
    }

    // MARK: One column at a time

    /// The column a board shows on a screen that has room for one: the one the user went to last. A board starts
    /// with what is under way.
    public var shownColumn: TaskGroup.ID? { shownColumn(of: place) }

    public func showColumn(_ column: TaskGroup.ID) {
        shownColumns[view] = column
    }

    private func shownColumn(of place: TrackerPlace) -> TaskGroup.ID? {
        shownColumns[place.view].flatMap { id in
            results[place]?.groups.contains { $0.id == id } == true ? id : nil
        }
    }

    // MARK: The Tasks

    /// The Tasks of the open view; nil until they are loaded.
    public var result: ViewResult? { results[place] }

    /// The groups in the order shown: sections of the list or columns of the board.
    public var groups: [TaskGroup] { result?.groups ?? [] }

    /// The swimlanes of a board, or how a list divides its groups: what Tasks of the view have, in order and without
    /// the Tasks. nil when the groups are not divided. See `TaskGroup.part(in:)`.
    public var lanes: [TaskGroup]? { result?.subgroupTotals }

    /// Whether a message takes the place of the groups. The columns of an empty board still take new Tasks, except
    /// those of Today, which are too different for a Task to start in. With a filter the message says that it may be
    /// the reason.
    public var showsEmptyState: Bool {
        guard let result, result.groups.allSatisfy(\.allTasks.isEmpty) else { return false }
        return place.layout == .list || view == .today || options.hasFilter
    }

    /// What decides which Tasks the screen shows. When it changes, call `refresh()`.
    public struct Request: Hashable, Sendable {
        var place: TrackerPlace
        var query: ViewQuery
    }

    public var request: Request { Request(place: place, query: options.query) }

    /// Shows the Tasks of a group in this order until the next refresh.
    func showOrder(_ tasks: [Task], in part: GroupPart) {
        guard let index = groups.firstIndex(where: { $0.id == part.group.id }) else { return }
        guard let subgroup = part.subgroup else {
            results[place]?.groups[index].tasks = tasks
            return
        }
        guard let inner = groups[index].subgroups?.firstIndex(where: { $0.id == subgroup.id }) else { return }
        results[place]?.groups[index].subgroups?[inner].tasks = tasks
    }

    /// Loads what the open view shows.
    public func refresh() async {
        do {
            let projects = try await commands.execute(ListProjects(), as: .user)
            if projects != self.projects { self.projects = projects }
            if case .project(let id) = view, !projects.contains(where: { $0.id == id }) {
                open(.today)  // The Project is gone, perhaps deleted on another device.
            }
            try await refreshEpics()
            let savedView = savedView
            take(try await commands.execute(ListSavedViews(), as: .user))
            if case .saved(let id) = view, !savedViews.contains(where: { $0.id == id }) {
                open(.today)
                errorMessage = savedView.map { "The Saved view “\($0.name)” no longer exists." }
            }
            let request = request
            let place = request.place
            let result = try await commands.execute(ListTasks(request.query), as: .user).arranged(for: place.layout)
            // An answer to a question that changed meanwhile could arrive after the newer one's.
            if request == self.request || place != self.place, results[place] != result { results[place] = result }
            if place.layout == .board, shownColumn(of: place) == nil {
                shownColumns[place.view] = result.columnToStartWith
            }
            let today = try await commands.execute(ListTasks(.today()), as: .user)
            if today.count != todayCount { todayCount = today.count }
            // Today looks at every Project, so it knows the sprints of all.
            let sprints = (today.sprints ?? []).filter { $0.phase != .past }
            if sprints != self.sprints { self.sprints = sprints }
            if leaveProjectWithoutSprints() { await refresh() }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func refreshEpics() async throws(CommandError) {
        let epics = try await commands.execute(ListEpics(), as: .user).map { EpicSummary($0.epic) }
        if case .epic(let id, let project) = view, !epics.contains(where: { $0.id == id }) {
            // The epic is gone: on to its Project, where its Tasks are, unless that is gone too.
            open(projects.contains { $0.id == project } ? .project(project) : .today)
        }
        if epics != self.epics { self.epics = epics }
    }

    /// Refreshes whenever the Tracker data changes, also by sync, until the calling task is cancelled.
    public func followUpdates() async {
        let updates = await commands.updates()
        await refresh()  // Whatever changed before the subscription.
        for await _ in updates {
            await refresh()
        }
    }
}
