import Foundation
import Observation

/// One Task opened as a page and edited in place: what it shows and what the user can change there, shared by
/// Mac and iPhone. There is no Save: a text is saved when its field is left, everything else at once, each with
/// its own command, so every change can be undone on its own. The page follows changes from sync and Agents
/// without touching what the user is typing.
@MainActor
@Observable
public final class TaskPageModel: SavesTypedTexts {
    public enum State: Hashable, Sendable {
        case loading
        case shown
        /// Moved to Trash while it was open; `restore()` brings it back.
        case inTrash
        /// The Task no longer exists.
        case gone
    }

    /// The Task's id: stays valid when its Task key changes.
    public let taskID: Task.ID
    public let commands: CommandLayer

    public internal(set) var state: State = .loading
    /// The Task as stored, with its Status and the Note it came from; the last known one when it is in Trash.
    public internal(set) var details: TaskDetails?
    /// The Statuses the Task can have, in order: those of its own set.
    public private(set) var statuses: [Status] = []
    public private(set) var projects: [Project] = []
    /// The labels the Task can have, the Agents Organaiser knows, and the epics and sprints of the Project.
    public private(set) var labels: [TaskLabel] = []
    public private(set) var agents: [String] = []
    public private(set) var epics: [EpicSummary] = []
    public private(set) var sprints: [Sprint] = []
    private(set) var milestones: [MilestoneSummary] = []
    public var title = TextDraft()
    public var description = TextDraft()
    /// The text of the Checklist item being added.
    public var newItem = "" {
        didSet { if newItem != oldValue { keepUnsentTexts() } }
    }
    /// What the user types in the Checklist items.
    var itemDrafts: [ChecklistItem.ID: TextDraft] = [:]
    /// The title of the subtask being added.
    public var newSubtask = "" {
        didSet { if newSubtask != oldValue { keepUnsentTexts() } }
    }
    /// Whether the field for a new subtask was asked for.
    public var isAddingSubtask = false
    /// The Comments and changes that are loaded.
    var timeline = TaskTimeline()
    /// The folds of the timeline that the user has opened.
    var unfoldedChanges: Set<TaskTimelineEntry.ID> = []
    /// The Comment being written.
    public var newComment = "" {
        didSet { if newComment != oldValue { keepUnsentTexts() } }
    }
    /// The Comments being edited, with what the user types.
    var commentEdits: [Comment.ID: TextDraft] = [:] {
        didSet { if commentEdits != oldValue { keepUnsentTexts() } }
    }
    /// The Events the Task was scheduled in; a deleted one has no `event` (a dead link).
    public internal(set) var linkedEvents: [LinkedEvent] = []
    public internal(set) var calendars: [CalendarInfo] = []
    /// Why the Events cannot be shown and no new one can be made, e.g. without calendar access.
    public internal(set) var calendarMessage: String?
    /// The Capture the Task was created from (on any device), if any.
    public internal(set) var captureSource: Capture?

    /// The open menu. A shortcut opens one by setting it.
    public var openMenu: Menu? {
        willSet {
            guard let newValue, newValue != openMenu else { return }
            // The second step of "Add" stays where the first one was.
            openedAtAddControl = openMenu == .add || isAtAddControl(newValue)
        }
        didSet { if openMenu != oldValue { menuContent = openMenu.map(menu) } }
    }
    /// Where the open menu opened. It stays there when a choice in it lists the property, or takes it off the list.
    private(set) var openedAtAddControl = false
    /// The entries of the open menu, with the values as they were when it opened. Pass its choice to `choose(_:)`.
    public private(set) var menuContent: PropertyMenuModel?
    /// Whether the user is asked for a calendar and a time for a new Event.
    public var isScheduling = false
    /// Why the last change was not saved, in user-facing English.
    public var errorMessage: String?

    /// Counts loads and saves; a load that is no longer the latest is dropped.
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var runningCommands = 0
    /// The Task's links when `linkedEvents` was loaded; nil before the first time.
    @ObservationIgnored var loadedEventLinks: [EventLink]?
    @ObservationIgnored let commentDrafts: any CommentDraftStore
    @ObservationIgnored var hasRestoredComments = false
    /// Whether this device keeps the new Checklist item and subtask too: from the first time the user left the app
    /// in the middle of one. Closing the page adds them, so there is nothing to keep before.
    @ObservationIgnored var keepsNewTexts = false
    /// The most items of the timeline to load, the latest ones.
    @ObservationIgnored var timelineLimit = 500

    /// - Parameter commentDrafts: where this device keeps Comments that are written but not sent.
    public init(
        commands: CommandLayer, taskID: Task.ID, commentDrafts: any CommentDraftStore = InMemoryCommentDraftStore()
    ) {
        self.commands = commands
        self.taskID = taskID
        self.commentDrafts = commentDrafts
    }

    /// How commands refer to the Task.
    var reference: String { taskID.uuidString }

    // MARK: Loading

    /// Shows the Task and keeps it up to date until the calling task is canceled.
    public func follow() async {
        await commands.follow { await refresh() }
    }

    /// Takes over what is stored now.
    public func refresh() async {
        // A running command refreshes when it is done.
        guard runningCommands == 0 else { return }
        revision += 1
        let revision = revision
        do {
            let details = try await commands.execute(GetTask(task: reference), as: .user)
            let projects = try await commands.execute(ListProjects(), as: .user)
            let project = projects.first { $0.id == details.task.projectID }
            let statuses = try await commands.execute(ListStatuses(projectKey: project?.key), as: .user)
            let labels = try await commands.labels(forTasksIn: project)
            let agents = try await commands.agents()
            let epics = try await commands.epics(of: project)
            let sprints = try await commands.sprints(of: project)
            let milestones = try await commands.milestones(of: project)
            // `details` has only the latest items, and long Comments shortened.
            let timeline = try await commands.execute(
                ListTaskTimeline(task: reference, limit: timelineLimit), as: .user)
            guard revision == self.revision else { return }
            (self.projects, self.statuses) = (projects, statuses)
            (self.labels, self.agents) = (labels, agents)
            (self.epics, self.milestones, self.sprints) = (epics, milestones, sprints)
            let isFirst = self.details == nil
            show(details)
            receive(timeline)
            if isFirst { await findCaptureSource() }
            if loadedEventLinks != details.task.eventLinks ?? [] { await refreshEvents() }
        } catch {
            guard revision == self.revision else { return }
            switch error {
            case .inTrash: state = .inTrash
            case .notFound: state = .gone
            default: errorMessage = error.localizedDescription
            }
        }
    }

    private func show(_ details: TaskDetails) {
        self.details = details
        state = .shown
        title.receive(details.task.title)
        description.receive(details.task.description ?? "")
        receiveItems(details.task.checklistItems)
    }

    // MARK: Changing

    /// Runs a command of the user and shows its result. Returns nil when it failed; `errorMessage` says why, unless
    /// it runs `quietly`, and `onFailure` takes back what the page showed ahead of the command.
    @discardableResult
    func run<C: Command>(_ command: C, quietly: Bool = false, onFailure: () -> Void = {}) async -> C.Output? {
        do {
            let output = try await perform(command, onFailure: onFailure)
            errorMessage = nil
            return output
        } catch {
            if !quietly { errorMessage = error.message(forOne: true) }
            return nil
        }
    }

    /// Runs a command of the user and shows its result; the caller shows the error.
    func perform<C: Command>(
        _ command: C, onFailure: () -> Void = {}
    ) async throws(CommandError) -> C.Output {
        revision += 1
        runningCommands += 1
        let result: Result<C.Output, CommandError>
        do {
            result = .success(try await commands.execute(command, as: .user))
        } catch {
            result = .failure(error)
            onFailure()
        }
        runningCommands -= 1
        await refresh()
        return try result.get()
    }

    /// Saves the title when it changed. An empty one goes back to the stored title.
    public func saveTitle(leavingApp: Bool = false) async {
        guard let new = newTitle else {
            if !leavingApp { title.takeStored() }
            return
        }
        let before = title
        title.saving(new)
        await run(EditTask(task: reference, title: new), quietly: leavingApp) {
            title.savingFailed(new, before: before)
        }
    }

    /// Saves the description when it changed; an empty one is removed.
    public func saveDescription(leavingApp: Bool = false) async {
        guard let new = newDescription else {
            if !leavingApp { description.takeStored() }
            return
        }
        let before = description
        description.saving(new)
        await run(EditTask(task: reference, description: new), quietly: leavingApp) {
            description.savingFailed(new, before: before)
        }
    }

    /// Saves what the user has changed as they leave the app for a moment. A new Checklist item or subtask that is
    /// half typed stays in its field and creates nothing; this device keeps it in case the app ends meanwhile.
    public func saveChangedTexts() async {
        keepsNewTexts = true
        keepUnsentTexts()
        await saveTitle(leavingApp: true)
        await saveDescription(leavingApp: true)
        for item in checklist { await saveItem(item.id, leavingApp: true) }
    }

    /// Saves the texts the user has typed as the page closes, and adds the new Checklist item and subtask.
    public func saveTexts() async {
        await saveTitle()
        await saveDescription()
        for item in checklist { await saveItem(item.id) }
        await addItem()
        await addSubtasks()
    }

    /// The commands that would save what the user has typed, for an app that quits and cannot wait for this model.
    public var unsavedCommands: [any Command] {
        let hasTexts = newTitle != nil || newDescription != nil
        let texts = hasTexts ? [EditTask(task: reference, title: newTitle, description: newDescription)] : []
        return texts + unsavedItemCommands + (newSubtasksCommand.map { [$0] } ?? [])
    }

    public var forgetsKeptText: @Sendable (any Command) -> Void {
        { [commentDrafts, taskID] command in
            var kept = commentDrafts.load(of: taskID)
            if command is AddChecklistItem { kept.newItem = nil }
            if command is CreateTasks { kept.newSubtask = nil }
            commentDrafts.save(kept, of: taskID)
        }
    }

    /// The title to save; nil when there is nothing to save. A title is one line.
    private var newTitle: String? {
        guard title.hasChanges else { return nil }  // An Agent may have stored several lines.
        let text = title.text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return text.isEmpty || text == title.stored ? nil : text
    }

    /// The description to save; nil when there is nothing to save.
    private var newDescription: String? {
        guard description.hasChanges else { return nil }
        let text = description.text.trimmed
        return text == description.stored ? nil : text
    }

    /// Takes the Task out of Trash.
    public func restore() async {
        await run(RestoreFromTrash(item: taskID))
    }

    /// Moves the Task to Trash. Returns whether it succeeded.
    public func moveToTrash() async -> Bool {
        await run(DeleteTask(task: reference)) != nil
    }
}
