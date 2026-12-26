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
        case note(Note)
        case event(Event)
        case view(TrackerViewID)
        /// The page of an epic.
        case epic(Epic.ID)
        case settings(SettingsPage)
        /// A value of the property that is being set.
        case value(PropertyChoice)
        /// One of the `PickList` that a screen shows, by its id.
        case option(String)
    }

    /// One of the things a screen lets the user choose from.
    public struct Option: Sendable, Identifiable {
        public let id: String
        public let title: String
        public var detail: String?
        public var systemImage: String
        public var isCurrent: Bool

        public init(
            id: String, title: String, detail: String? = nil, systemImage: String = "folder", isCurrent: Bool = false
        ) {
            self.id = id
            self.title = title
            self.detail = detail
            self.systemImage = systemImage
            self.isCurrent = isCurrent
        }
    }

    /// A list a screen lets the user choose from, such as the Projects to move Notes to.
    struct PickList {
        let prompt: String
        /// What the choice is for, e.g. "2 Notes".
        let context: String?
        let options: [Option]
        let choose: @MainActor (Option.ID) -> Void
    }

    public struct Entry: Hashable, Sendable, Identifiable {
        public let id: String
        public let target: Target
        public let title: String
        /// A Task key, a Project key, or the date of "Tomorrow".
        public var detail: String?
        /// The keys to press here instead.
        public var keys: String?
        /// Whether the Tasks have this value now.
        public var isCurrent = false
        /// Whether the sprint that the entry opens runs now or is still to come.
        public var sprintPhase: SprintPhase?
        /// The icon of an option of a `PickList`.
        public var systemImage: String?

        public var action: AppAction? { if case .action(let action) = target { action } else { nil } }
    }

    public struct Section: Hashable, Sendable, Identifiable {
        public let id: String
        public var title: String?
        public var entries: [Entry]
    }

    struct Found {
        var text = ""
        var tasks = QuickSearchResult()
        var notes: [Note] = []
        var events: [Event] = []
    }

    /// More than anyone reads: typing on is quicker than scrolling.
    private static let mostTasks = 20
    private static let mostOthers = 8

    public private(set) var isOpen = false
    /// What was typed to find something, also while a value is chosen.
    private var query = ""
    /// What was found for the last text whose search is done. It is shown until the next one is, all at once.
    private(set) var found = Found()
    /// What the actions for Tasks were for when the palette opened.
    private var openedSubject: TaskActionsModel.Subject?
    private var openedStep: TaskActionsModel.ValueMenu?
    private(set) var pickList: PickList?
    private var highlight = MenuHighlight<Entry.ID>()
    @ObservationIgnored unowned let actions: TaskActionsModel
    @ObservationIgnored private var searching: _Concurrency.Task<Void, Never>?
    /// The Events to look among, read at the first letter and again after a change.
    @ObservationIgnored private var events: _Concurrency.Task<EventSearch?, Never>?
    /// Counts the openings: a value menu that was asked for in an earlier one comes too late.
    @ObservationIgnored private var opening = 0

    init(actions: TaskActionsModel) {
        self.actions = actions
    }

    var tracker: TrackerModel { actions.tracker }

    // MARK: Opening and closing

    public func toggle() {
        if isOpen { close() } else { open() }
    }

    func open() {
        guard actions.clearForOverlay() else { return }
        opening += 1
        openedSubject = actions.subject
        openedStep = nil
        pickList = nil
        query = ""
        found = Found()
        highlight.set(nil)
        isOpen = true
    }

    /// Shows a list of its own instead of the actions. `choose` gets the id of the option, after the palette closed.
    public func pick(
        _ prompt: String, for context: String? = nil, from options: [Option],
        choose: @escaping @MainActor (Option.ID) -> Void
    ) {
        open()
        if isOpen { pickList = PickList(prompt: prompt, context: context, options: options, choose: choose) }
    }

    public func close() {
        searching?.cancel()
        searching = nil
        events = nil
        pickList = nil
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

    var hasSubject: Bool { openedSubject != nil && openedSubject == actions.subject }

    /// The step where a value is chosen, as long as its Tasks are there.
    var step: TaskActionsModel.ValueMenu? { hasSubject ? openedStep : nil }

    public var isChoosingValue: Bool { step != nil }

    /// The Tasks the actions are for: "ORG-12 Fix the login" or "3 Tasks"; nil when there are none.
    public var context: String? {
        if let pickList { return pickList.context }
        return hasSubject ? actions.subjectName : actions.shownScreen?.subjectName
    }

    /// Says why the actions for Tasks went away.
    public var notice: String? {
        guard isOpen, let openedSubject, !hasSubject else { return nil }
        return openedSubject == .selection ? "The Tasks are no longer here." : "The Task is no longer here."
    }

    // MARK: Typing

    public var prompt: String { step?.content.prompt ?? pickList?.prompt ?? "Type a command or search everything…" }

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
        guard pickList == nil, !MenuSearch(text).isEmpty else {
            found = Found()
            searching = nil
            return
        }
        let events = events ?? _Concurrency.Task { [commands = tracker.commands] in
            try? await commands.execute(ReadEventSearch(), as: .user)
        }
        self.events = events
        searching = _Concurrency.Task { [weak self, commands = tracker.commands] in
            guard !_Concurrency.Task.isCancelled else { return }  // Typed on before this one started.
            let tasks = try? await commands.execute(QuickSearch(text: text, limit: Self.mostTasks), as: .user)
            let notes = try? await commands.execute(FindNotes(text: text, limit: Self.mostOthers), as: .user)
            let found = await events.value?.find(text, limit: Self.mostOthers)
            guard let self, !_Concurrency.Task.isCancelled else { return }
            self.found = Found(
                text: text, tasks: tasks ?? QuickSearchResult(), notes: notes ?? [], events: found ?? [])
        }
    }

    /// Searches again whenever the Tracker data or the calendars change, until the calling task is cancelled.
    public func followUpdates() async {
        async let calendars: Void = searchAgain(after: tracker.commands.calendarChanges())
        await searchAgain(after: tracker.commands.updates())
        await calendars
    }

    private func searchAgain(after changes: AsyncStream<Void>) async {
        for await _ in changes {
            events = nil
            search()
        }
    }

    /// Waits until everything for the typed text is found.
    func settle() async {
        while let searching {
            await searching.value
            if searching == self.searching { break }
        }
        await step?.content.settle()
    }

    // MARK: Moving and choosing

    private var ids: [Entry.ID] { sections.flatMap { $0.entries.map(\.id) } }

    /// The entry Return chooses: the first until the user moves on, among values the current one. The pointer does not
    /// move it: a click chooses what it is over.
    public var highlightedID: Entry.ID? {
        if let step { return step.content.highlightedID }
        return highlight.id(in: ids)
    }

    /// After the last entry comes the first one again.
    public func moveHighlight(by step: Int) {
        if let menu = self.step {
            menu.content.moveHighlight(by: step)
        } else {
            highlight.move(by: step, in: ids, wraps: true)
        }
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
            // The screen of another Area has its own way to choose, e.g. a Project for a Note.
            if hasSubject, let property = EditableProperty.allCases.first(where: { $0.action == action }) {
                highlight.set(id)  // Still there when the user comes back.
                await openValues(of: property)
            } else {
                close()
                actions.perform(action)
            }
        case .value(let choice):
            guard let step else { return }
            if !step.content.keepsOpen(after: choice) { close() }  // A Task can have several labels.
            actions.choose(choice, in: step)
        case .option(let id):
            let choose = pickList?.choose
            close()
            choose?(id)
        default:
            close()
            show(entry.target)
        }
    }

    /// Goes to what was found.
    private func show(_ target: Target) {
        switch target {
        case .task(let found):
            actions.stopPeeking()
            tracker.navigator.open(task: found.id)
        case .note(let note): tracker.navigator.perform(.showNote(note.id))
        case .event(let event): tracker.navigator.perform(.showEvent(event))
        case .view(let view):
            tracker.open(view)
            tracker.navigator.show(.tracker)
        case .epic(let id):
            tracker.navigator.show(.tracker)
            tracker.navigator.open(.epic(id))
        case .settings(let page): tracker.navigator.open(settings: page)
        case .action, .value, .option: break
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
