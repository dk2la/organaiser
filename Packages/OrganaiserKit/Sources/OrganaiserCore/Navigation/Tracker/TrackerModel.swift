import Observation

/// What the Tracker shows, without any UI: the open view with its options, its Tasks, the open Task and how far
/// each view is scrolled. It lives as long as the app, so switching to another Area or app and back keeps the
/// place; a fresh start opens Today.
///
/// The screen calls `refresh()` when `request` changes and runs `followUpdates()` while it is there. Every change
/// goes through the command layer.
@MainActor
@Observable
public final class TrackerModel {
    public let commands: CommandLayer
    /// The search, whose results take the place of the view.
    public let search: TaskSearchModel

    public private(set) var view: TrackerViewID = .today
    /// The filter and display options of the open view, its layout among them.
    public private(set) var options: ViewOptionsModel
    /// The Task that is open over the view.
    public private(set) var openTask: Task.ID?
    /// Every Project, for the sidebar.
    public private(set) var projects: [Project] = []
    /// How many Tasks the Today list has; nil until it is known.
    public private(set) var todayCount: Int?
    /// The Task being written; nil when the field for it is closed.
    public var newTask: NewTaskDraft?
    /// The last command error, shown until the next change or until the user closes it.
    public var errorMessage: String?

    /// The latest Tasks of each place shown so far, so going back to one shows it at once.
    private var results: [TrackerPlace: ViewResult] = [:]
    /// The column each board shows where only one fits on the screen.
    private var shownColumns: [TrackerViewID: TaskGroup.ID] = [:]
    @ObservationIgnored private var optionsOfViews: [TrackerViewID: ViewOptionsModel] = [:]
    @ObservationIgnored private var scrollOffsets: [ScrollArea: Double] = [:]

    public init(commands: CommandLayer) {
        self.commands = commands
        search = TaskSearchModel(commands: commands)
        options = Self.options(of: .today, commands)
        optionsOfViews[.today] = options
    }

    // MARK: The place

    /// The view and layout on the screen.
    public var place: TrackerPlace { TrackerPlace(view: view, layout: options.layout) }

    /// Opens a view, with the options and at the scroll position it was left in. Closes the open Task and the search.
    public func open(_ view: TrackerViewID) {
        let options = optionsOfViews[view] ?? Self.options(of: view, commands)
        optionsOfViews[view] = options
        self.view = view
        self.options = options
        openTask = nil
        newTask = nil
        search.text = ""
    }

    /// Shows the same Tasks as a board instead of a list, or the other way round.
    public func switchLayout() {
        options.setLayout(options.layout == .list ? .board : .list)
    }

    /// Opens a Task. This is the one way to a Task in the Tracker.
    public func open(task: Task.ID) {
        openTask = task
    }

    public func closeTask() {
        openTask = nil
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

    private static func options(of view: TrackerViewID, _ commands: CommandLayer) -> ViewOptionsModel {
        ViewOptionsModel(commands: commands, base: view.base, settings: view.settings)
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

    /// Whether a message takes the place of the groups. The columns of an empty board still take new Tasks, except
    /// those of Today, which are too different for a Task to start in.
    public var showsEmptyState: Bool {
        guard let result, result.groups.allSatisfy(\.allTasks.isEmpty), newTaskGroup == nil else { return false }
        return place.layout == .list || view == .today
    }

    /// What decides which Tasks the screen shows. When it changes, call `refresh()`.
    public struct Request: Hashable, Sendable {
        var place: TrackerPlace
        var query: ViewQuery
    }

    public var request: Request { Request(place: place, query: options.query) }

    /// Shows the Tasks of a group in this order until the next refresh.
    func showOrder(_ tasks: [Task], in group: TaskGroup) {
        guard let index = groups.firstIndex(where: { $0.id == group.id }) else { return }
        results[place]?.groups[index].tasks = tasks
    }

    /// Loads what the open view shows.
    public func refresh() async {
        do {
            let projects = try await commands.execute(ListProjects(), as: .user)
            if projects != self.projects { self.projects = projects }
            if case .project(let id) = view, !projects.contains(where: { $0.id == id }) {
                open(.today)  // The Project is gone, perhaps deleted on another device.
            }
            let request = request
            let place = request.place
            let result = try await commands.execute(ListTasks(request.query), as: .user).arranged(for: place.layout)
            // An answer to a question that changed meanwhile could arrive after the newer one's.
            if request == self.request || place != self.place, results[place] != result { results[place] = result }
            if place.layout == .board, shownColumn(of: place) == nil {
                shownColumns[place.view] = result.columnToStartWith
            }
            let count = try await commands.execute(ListTasks(.today()), as: .user).count
            if count != todayCount { todayCount = count }
        } catch {
            errorMessage = error.localizedDescription
        }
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
