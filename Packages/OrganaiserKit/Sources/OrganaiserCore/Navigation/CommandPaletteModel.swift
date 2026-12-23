import Observation

/// The command palette without any UI: finds actions, Tasks, Projects and views while the user types, and carries out
/// what is chosen. Actions run through `TaskActionsModel.perform(_:on:)`, values through its `ValueMenu`: the palette
/// has no way of its own to change a Task.
///
/// The actions for Tasks are for those the keys would act on when the palette opened. When these are gone, e.g. by
/// sync, the actions leave the palette; they never move on to another Task.
@MainActor
@Observable
public final class CommandPaletteModel {
    /// What an entry does when it is chosen.
    public enum Target: Hashable, Sendable {
        case action(AppAction)
        case task(TaskSearchResult)
        case view(TrackerViewID)
        /// The page of an epic.
        case epic(Epic.ID)
        /// A value of the property that is being set.
        case value(PropertyChoice)
    }

    public struct Entry: Hashable, Sendable, Identifiable {
        public let id: String
        public let target: Target
        public let title: String
        /// A Project key, or the date of "Tomorrow".
        public var detail: String?
        /// The main shortcut.
        public var keys: String?
        /// Whether the Tasks have this value now.
        public var isCurrent = false
        /// Whether the sprint that the entry opens runs now or is still to come.
        public var sprintPhase: SprintPhase?

        public var action: AppAction? { if case .action(let action) = target { action } else { nil } }
    }

    public struct Section: Hashable, Sendable, Identifiable {
        public let id: String
        public var title: String?
        public var entries: [Entry]
    }

    private struct Found {
        var text = ""
        var tasks = QuickSearchResult()
    }

    /// More than anyone reads: typing on is quicker than scrolling.
    private static let mostTasks = 20

    public private(set) var isOpen = false
    /// What was typed to find something, also while a value is chosen.
    private var query = ""
    /// What was found for the last text whose search is done. It is shown until the next one is, all at once.
    private var found = Found()
    /// What the actions for Tasks were for when the palette opened.
    private var openedSubject: TaskActionsModel.Subject?
    private var openedStep: TaskActionsModel.ValueMenu?
    private var highlight = MenuHighlight<Entry.ID>()
    @ObservationIgnored private unowned let actions: TaskActionsModel
    @ObservationIgnored private var searching: _Concurrency.Task<Void, Never>?
    /// Counts the openings: a value menu that was asked for in an earlier one comes too late.
    @ObservationIgnored private var opening = 0

    init(actions: TaskActionsModel) {
        self.actions = actions
    }

    private var tracker: TrackerModel { actions.tracker }

    // MARK: Opening and closing

    public func toggle() {
        if isOpen { close() } else { open() }
    }

    func open() {
        guard actions.newTask == nil else { return }  // The dialog for a new Task stands over everything.
        actions.update()
        actions.closeMenu()
        actions.activePage?.openMenu = nil
        opening += 1
        openedSubject = actions.subject
        openedStep = nil
        query = ""
        found = Found()
        highlight.set(nil)
        isOpen = true
    }

    public func close() {
        searching?.cancel()
        searching = nil
        openedStep = nil
        isOpen = false
    }

    /// Escape: from the values back to the actions, as they were, then out of the palette.
    public func goBack() {
        if step == nil { close() } else { openedStep = nil }
    }

    /// ⌫ in an empty field goes back too. False when it is for the field, or there is nothing to go back to.
    public func deleteBackward() -> Bool {
        guard isChoosingValue, text.isEmpty else { return false }
        goBack()
        return true
    }

    // MARK: What it is for

    private var hasSubject: Bool { openedSubject != nil && openedSubject == actions.subject }

    /// The step where a value is chosen, as long as its Tasks are there.
    private var step: TaskActionsModel.ValueMenu? { hasSubject ? openedStep : nil }

    public var isChoosingValue: Bool { step != nil }

    /// The Tasks the actions are for: "ORG-12 Fix the login" or "3 Tasks"; nil when there are none.
    public var context: String? { hasSubject ? actions.subjectName : nil }

    /// Says why the actions for Tasks went away.
    public var notice: String? {
        guard isOpen, let openedSubject, !hasSubject else { return nil }
        return openedSubject == .selection ? "The Tasks are no longer here." : "The Task is no longer here."
    }

    // MARK: Typing

    public var prompt: String { step?.content.prompt ?? "Type an action, a Task or a Task key…" }

    public var text: String {
        get { step?.content.text ?? query }
        set {
            if let step {
                step.content.text = newValue
            } else if query != newValue {
                query = newValue
                highlight.set(nil)
                search()
            }
        }
    }

    /// Looks for the text again. Call it when the Tracker data changes.
    func search() {
        searching?.cancel()
        let text = query
        guard !MenuSearch(text).isEmpty else {
            found = Found()
            searching = nil
            return
        }
        searching = _Concurrency.Task { [weak self, commands = tracker.commands] in
            guard !_Concurrency.Task.isCancelled else { return }  // Typed on before this one started.
            let tasks = try? await commands.execute(QuickSearch(text: text, limit: Self.mostTasks), as: .user)
            guard let self, !_Concurrency.Task.isCancelled else { return }
            found = Found(text: text, tasks: tasks ?? QuickSearchResult())
        }
    }

    /// Searches again whenever the Tracker data changes, until the calling task is cancelled.
    public func followUpdates() async {
        for await _ in await tracker.commands.updates() { search() }
    }

    /// Waits until everything for the typed text is found.
    func settle() async {
        while let searching {
            await searching.value
            if searching == self.searching { break }
        }
        await step?.content.settle()
    }

    // MARK: Entries

    /// What to show, best first; without a text everything but the Tasks.
    public var sections: [Section] {
        guard isOpen else { return [] }
        if let step {
            let entries = step.content.entries.map {
                Entry(
                    id: $0.id, target: .value($0.choice), title: $0.name, detail: $0.detail,
                    isCurrent: $0.isCurrent)
            }
            return Self.filled([Section(id: "values", entries: entries)])
        }
        let search = MenuSearch(found.text)
        return Self.filled(search.isEmpty ? allActions + places : matches(search))
    }

    private static func filled(_ sections: [Section]) -> [Section] { sections.filter { !$0.entries.isEmpty } }

    private var taskActions: [AppAction] { hasSubject ? actions.taskActions().flatMap(\.self) : [] }

    private var allActions: [Section] {
        [Section(id: "actions", title: "Actions", entries: taskActions.map(entry))]
            + [ActionGroup.create, .goTo, .savedView, .general, .select].map { group in
                Section(
                    id: group.title, title: group.title,
                    entries: group.actions.filter(actions.offers).map(entry))
            }
    }

    private func matches(_ search: MenuSearch) -> [Section] {
        let offered = taskActions + AppAction.allCases.filter(actions.offers)
        // The key of an action, such as S, finds it first. Otherwise an action is meant only when a word of it begins
        // with the text; Tasks and Projects are looked for in full.
        let withKey = offered.filter { $0.singleKeys.contains(where: search.isExactly) }
        let actions = withKey + search.matches(
            offered.filter { !withKey.contains($0) }, insideWords: false, name: \.title, others: \.otherWords)
        return [
            Section(id: "key", title: "Task key", entries: found.tasks.withKey.map { [Self.entry($0)] } ?? []),
            Section(id: "actions", title: "Actions", entries: actions.map(entry)),
            Section(id: "tasks", title: "Tasks", entries: found.tasks.others.map(Self.entry))
        ] + places.map { section in
            var section = section
            section.entries = search.matches(section.entries, name: \.title) { $0.detail.map { [$0] } ?? [] }
            return section
        }
    }

    /// The Projects, the epics that are not over and the views. Today is an action, with its keys.
    private var places: [Section] {
        [
            Section(id: "projects", title: "Projects", entries: tracker.projects.map {
                Entry(
                    id: "project:\($0.id)", target: .view(.project($0.id)), title: $0.name, detail: $0.key)
            }),
            Section(id: "epics", title: "Epics", entries: tracker.epics.filter { !$0.state.isClosed }.map { epic in
                Entry(
                    id: "epic:\(epic.id)", target: .epic(epic.id), title: epic.name,
                    detail: tracker.projects.first { $0.id == epic.projectID }?.key)
            }),
            Section(id: "sprints", title: "Sprints", entries: tracker.projects.flatMap { project in
                tracker.sprints(of: project.id).map {
                    Entry(
                        id: "sprint:\($0.id)", target: .view(.sprint($0.number, project: project.id)), title: $0.name,
                        detail: "\(project.name), \($0.dates(in: tracker.commands.locale))", sprintPhase: $0.phase)
                }
            }),
            Section(id: "views", title: "Views", entries: [
                Entry(id: "view:all", target: .view(.allTasks), title: "All Tasks"),
                Entry(id: "view:none", target: .view(.withoutProject), title: "No Project")
            ] + tracker.savedViews.map {
                Entry(id: "view:\($0.id)", target: .view(.saved($0.id)), title: $0.name)
            })
        ]
    }

    private func entry(_ action: AppAction) -> Entry {
        Entry(
            id: "action:\(action)", target: .action(action), title: actions.title(of: action),
            keys: action.readableKeys.first)
    }

    private static func entry(_ found: TaskSearchResult) -> Entry {
        Entry(id: "task:\(found.id)", target: .task(found), title: found.task.title)
    }

    /// The Statuses among the values: the icon of a Started one depends on the others.
    public var statuses: [Status] { step?.content.statuses ?? [] }

    /// The Saved views, for their icons.
    public var savedViews: [SavedView] { tracker.savedViews }

    // MARK: Moving and choosing

    private var ids: [Entry.ID] { sections.flatMap { $0.entries.map(\.id) } }

    /// The entry Return chooses: the first until the user moves on, among values the current one.
    public var highlightedID: Entry.ID? {
        if let step { return step.content.highlightedID }
        return highlight.id(in: ids)
    }

    /// Highlights the entry the pointer is over.
    public func highlight(_ id: Entry.ID) {
        if let step { step.content.highlight(id) } else { highlight.set(id) }
    }

    public func moveHighlight(by step: Int) {
        if let menu = self.step { menu.content.moveHighlight(by: step) } else { highlight.move(by: step, in: ids) }
    }

    /// Return: the highlighted entry, for all of the text typed so far.
    public func chooseHighlighted() async {
        let opening = opening
        await settle()
        if opening == self.opening, let id = highlightedID { await choose(id) }
    }

    public func choose(_ id: Entry.ID) async {
        guard let entry = sections.lazy.flatMap(\.entries).first(where: { $0.id == id }) else { return }
        switch entry.target {
        case .action(let action):
            if let property = EditableProperty.allCases.first(where: { $0.action == action }) {
                highlight.set(id)  // Still there when the user comes back.
                await openValues(of: property)
            } else {
                close()
                actions.perform(action)
            }
        case .task(let found):
            close()
            actions.stopPeeking()
            tracker.navigator.open(task: found.id)
        case .view(let view):
            close()
            tracker.open(view)
            tracker.navigator.show(.tracker)
        case .epic(let id):
            close()
            tracker.navigator.show(.tracker)
            tracker.navigator.open(.epic(id))
        case .value(let choice):
            guard let step else { return }
            if !step.content.keepsOpen(after: choice) { close() }  // A Task can have several labels.
            actions.choose(choice, in: step)
        }
    }

    private func openValues(of property: EditableProperty) async {
        let opening = opening
        let menu = await actions.valueMenu(for: property)
        // The user may have closed the palette or gone on meanwhile, and the Tasks may be gone.
        guard isOpen, opening == self.opening, hasSubject, openedStep == nil else { return }
        openedStep = menu
        if menu == nil { close() }  // There is nothing to choose, and a notice in the window says why.
    }
}

private extension AppAction {
    /// The characters that run the action when pressed alone.
    var singleKeys: [String] {
        shortcuts.compactMap { shortcut in
            guard shortcut.keys.second == nil, shortcut.keys.first.modifiers.isEmpty,
                  case .character(let character) = shortcut.keys.first.key else { return nil }
            return String(character)
        }
    }
}
