import Foundation
import Observation

/// The dialog for a new Task, without any UI: what the user has written, what is filled in for them, and what
/// happens with the text when they leave. Mac, iPhone and the window over other apps show the same model.
///
/// The view runs `follow()` while it is there and closes when `isClosed` becomes true. One model is one opening of
/// the dialog; "Create more" writes the next Task in the same one.
///
/// Text is never lost: it is kept on this device with every change, so clicking away or quitting needs no question,
/// and the next dialog starts with it. Only `Esc` asks, because it can also mean "forget it".
@MainActor
@Observable
public final class NewTaskModel {
    /// What the dialog opens with.
    public enum Start: Hashable, Sendable {
        /// A new Task with these values, from the view or the group the user is in (`TrackerModel.newTaskFields`).
        case new(TaskFields = TaskFields())
        /// A saved draft. Creating the Task removes it.
        case draft(SavedDraft)
    }

    /// A Task to create below the new one.
    public struct Subtask: Hashable, Sendable, Identifiable {
        public let id: UUID
        public internal(set) var title: String
        /// What a draft holds for it besides the title.
        var rest: NewTask

        init(_ task: NewTask = NewTask(title: "")) {
            id = UUID()
            title = task.title
            rest = task
        }

        /// How many subtasks of its own a draft holds for it.
        public var subtaskCount: Int { rest.subtasks?.count ?? 0 }

        /// Whether there is something to create. Empty lines are skipped.
        var isFilledIn: Bool { !NewTaskModel.oneLine(title).isEmpty || !(rest.subtasks ?? []).isEmpty }
    }

    /// Everything the user can change.
    struct Content: Hashable {
        var title = ""
        var description = ""
        var subtasks: [Subtask] = []
        /// The other fields. The Project is its id here, which stays the same when its key changes.
        var fields = TaskFields()
        /// What the user chose to be without, although the parent has it ("No priority").
        var cleared: [ClearableTaskField] = []
        var note: Note.ID?
    }

    var content: Content {
        didSet { if content != oldValue { keepText() } }
    }
    /// What there is to choose from; nil until it is loaded.
    public private(set) var form: NewTaskForm?
    /// The draft the Task comes from, which creating or saving it replaces.
    public private(set) var draft: TaskDraft.ID?
    /// Whether the dialog started with text left in it earlier; `startOver()` puts that aside.
    public private(set) var isRestored = false
    /// What was left out because it is gone or belongs to another Project, e.g. "Labels"; empty for nothing.
    public internal(set) var leftOut: [String] = []
    /// Keeps the dialog open for the next Task after creating one.
    public var createsMore = false
    /// The Task created last, to confirm it while the dialog stays open.
    public private(set) var createdTask: Task?
    public private(set) var isCreating = false
    /// Whether the user is asked what to do with the text: `saveDraft()`, `discard()` or `keepWriting()`.
    public private(set) var isAskingToSaveDraft = false
    public private(set) var isClosed = false
    /// Why the last step failed, in user-facing English. The text stays as it was.
    public var errorMessage: String?

    /// The property whose menu is open.
    public var openMenu: EditableProperty? {
        didSet { if openMenu != oldValue { menuContent = openMenu.flatMap(menu) } }
    }
    /// The entries of the open menu. Pass its choices to `choose(_:)`.
    public private(set) var menuContent: PropertyMenuModel?

    @ObservationIgnored let commands: CommandLayer
    @ObservationIgnored private let store: any UnfinishedTaskStore
    @ObservationIgnored private let start: Start
    /// The content that needs no keeping: it is empty or saved as a draft.
    private var saved: Content?
    /// Other text left in the dialog earlier, until it is a draft.
    private var displaced: UnfinishedTask?
    @ObservationIgnored private var fitting: _Concurrency.Task<Void, Never>?

    /// - Parameter unfinished: where this device keeps text the user left in the dialog.
    public init(_ start: Start = .new(), commands: CommandLayer, unfinished: any UnfinishedTaskStore) {
        self.commands = commands
        self.start = start
        store = unfinished
        let left = unfinished.load()
        let first = Self.content(of: start)
        if let left, start.draft == nil || start.draft == left.draft {
            content = Content(left.task)
            draft = left.draft
            isRestored = true
        } else {
            content = first
            draft = start.draft
            saved = first
            displaced = left
        }
        if case .draft(let draft) = start, !isRestored { leftOut = Self.names(of: draft.dropped) }
    }

    private static func content(of start: Start) -> Content {
        switch start {
        case .new(let fields): Content(NewTask(title: "", fields: fields))
        case .draft(let draft): Content(draft.task)
        }
    }

    // MARK: Loading

    /// Loads what there is to choose from and keeps it up to date until the calling task is canceled.
    public func follow() async {
        let updates = await commands.updates()
        await saveDisplacedText()
        await fit()
        for await _ in updates { await fit() }
    }

    /// The dialog holds one text, so one left earlier becomes a draft when another draft is opened.
    private func saveDisplacedText() async {
        guard let displaced else { return }
        do {
            _ = try await commands.execute(SaveDraft(displaced.task, draft: displaced.draft), as: .user)
            self.displaced = nil
            keepText()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Makes the properties fit the Project and the Tracker data as they are now. What the user types or sets
    /// meanwhile stays.
    func fit() async {
        let previous = fitting
        let task = _Concurrency.Task {
            await previous?.value
            await fitOnce()
        }
        fitting = task
        await task.value
    }

    private func fitOnce() async {
        guard !isClosed else { return }
        do {
            var asked: Content
            var form: NewTaskForm
            repeat {
                asked = content
                form = try await commands.execute(PrepareNewTask(content.task(projectKey: nil)), as: .user)
            } while content.fields != asked.fields || content.cleared != asked.cleared
            var fitted = content
            fitted.take(form, askedFor: asked.subtasks)
            if content == saved { saved = fitted }
            self.form = form
            content = fitted
            if !form.dropped.isEmpty { leftOut = Self.names(of: form.dropped) }
            if let openMenu, menuContent == nil { menuContent = menu(openMenu) }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Keeping the text

    /// Whether there is text that is neither created nor saved.
    var hasUnsavedText: Bool { content != saved && !unfinished.isEmpty }

    private var unfinished: UnfinishedTask {
        UnfinishedTask(content.task(projectKey: nil), draft: draft)
    }

    private func keepText() {
        // Until the other text is a draft, the device has the only copy of it.
        guard !isClosed, displaced == nil else { return }
        store.save(hasUnsavedText ? unfinished : nil)
    }

    /// Whether `leave()` closes the dialog at once: the text is safe on this device and nothing is being saved.
    public var canLeave: Bool { !isCreating && (displaced == nil || !hasUnsavedText) }

    /// The user clicked away: closes the dialog. The text stays on this device.
    public func leave() {
        guard displaced == nil || !hasUnsavedText else { return escape() }
        guard !isCreating else { return }
        isClosed = true
    }

    /// `Esc`: closes the dialog, after asking about unsaved text.
    public func escape() {
        guard !isCreating else { return }
        if isAskingToSaveDraft {
            isAskingToSaveDraft = false
        } else if hasUnsavedText {
            openMenu = nil
            isAskingToSaveDraft = true
        } else {
            isClosed = true
        }
    }

    public func keepWriting() { isAskingToSaveDraft = false }

    /// Saves the text as a draft, which syncs, and closes the dialog.
    public func saveDraft() async {
        await fitting?.value
        guard !isClosed, !isCreating else { return }
        isCreating = true
        defer { isCreating = false }
        do {
            _ = try await commands.execute(SaveDraft(newTask, draft: draft), as: .user)
            close()
        } catch {
            isAskingToSaveDraft = false
            errorMessage = error.localizedDescription
        }
    }

    /// Forgets the text and closes the dialog. A draft it was opened from stays as it was.
    public func discard() { close() }

    /// Closes the dialog with nothing left to keep.
    private func close() {
        isAskingToSaveDraft = false
        isClosed = true
        if displaced == nil { store.save(nil) }
    }

    /// Puts text left earlier aside for good and starts with what the dialog was opened with.
    public func startOver() async {
        guard isRestored, !isCreating else { return }
        let first = Self.content(of: start)
        (isRestored, leftOut, errorMessage) = (false, [], nil)
        (draft, saved) = (start.draft, first)
        content = first
        await fit()
    }

    // MARK: Creating

    public var canCreate: Bool {
        !isCreating && !isClosed && !isAskingToSaveDraft && !Self.oneLine(content.title).isEmpty
    }

    /// Creates the Task with its subtasks as one change. Pressing `⌘Return` twice creates it once.
    public func create() async {
        guard canCreate else { return }
        isCreating = true
        defer { isCreating = false }
        // A Project chosen a moment ago still decides which Status and labels the Task gets.
        await fitting?.value
        do throws(CommandError) {
            let task: Task?
            if let draft {
                task = try await commands.execute(CreateTaskFromDraft(draft: draft, task: newTask), as: .user)
            } else {
                task = try await commands.execute(CreateTasks([newTask]), as: .user).first
            }
            createdTask = task
            errorMessage = nil
            if createsMore { await startNext() } else { close() }
        } catch {
            errorMessage = error.messageInDialog
        }
    }

    /// The next Task keeps the Project, the labels and the parent.
    private func startNext() async {
        var next = Content()
        next.fields.projectKey = content.fields.projectKey
        next.fields.labels = content.fields.labels
        next.fields.parent = content.fields.parent
        next.cleared = content.cleared.filter { $0 == .projectKey }
        (draft, isRestored, leftOut, saved) = (nil, false, [], next)
        content = next
        await fit()
    }

    /// The Task as the commands take it.
    private var newTask: NewTask { content.task(projectKey: values?.project?.key) }

    /// What the messages call the fields a form leaves out.
    nonisolated static func names(of fields: [String]) -> [String] {
        var names: [String] = []
        for field in fields {
            let name = switch field {
            case "projectKey": "Project"
            case "plannedDate": "Planned date"
            default: field.prefix(1).uppercased() + field.dropFirst()
            }
            if !names.contains(name) { names.append(name) }
        }
        return names
    }

    /// A title is one line, also when several were pasted.
    nonisolated static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

extension SavedDraft {
    /// What was left out of the draft, by the names the dialog uses, e.g. "Labels".
    public var leftOut: [String] { NewTaskModel.names(of: dropped) }
}

private extension NewTaskModel.Start {
    var draft: TaskDraft.ID? {
        if case .draft(let draft) = self { draft.id } else { nil }
    }
}

extension NewTaskModel.Content {
    init(_ task: NewTask) {
        title = task.title
        description = task.fields.description ?? ""
        subtasks = (task.subtasks ?? []).map { NewTaskModel.Subtask($0) }
        fields = task.fields
        fields.description = nil
        cleared = task.clear ?? []
        note = task.note
    }

    /// - Parameter projectKey: instead of the id of the Project.
    func task(projectKey: String?) -> NewTask {
        var fields = fields
        if fields.projectKey != nil, let projectKey { fields.projectKey = projectKey }
        let text = description.trimmingCharacters(in: .whitespacesAndNewlines)
        fields.description = text.isEmpty ? nil : text
        let subtasks = subtasks.filter(\.isFilledIn).map { subtask -> NewTask in
            var task = subtask.rest
            task.title = NewTaskModel.oneLine(subtask.title)
            return task
        }
        return NewTask(
            title: NewTaskModel.oneLine(title), note: note, fields: fields, clear: cleared.isEmpty ? nil : cleared,
            subtasks: subtasks.isEmpty ? nil : subtasks)
    }

    /// Takes over the properties of `form`; the texts are the user's.
    fileprivate mutating func take(_ form: NewTaskForm, askedFor asked: [NewTaskModel.Subtask]) {
        fields = form.task.fields
        fields.description = nil
        fields.projectKey = form.project?.id.uuidString
        cleared = form.task.clear ?? []
        note = form.task.note
        // The form has the subtasks that are filled in, in order.
        for (subtask, fitted) in zip(asked.filter(\.isFilledIn), form.task.subtasks ?? []) {
            guard let index = subtasks.firstIndex(where: { $0.id == subtask.id }) else { continue }
            subtasks[index].rest = fitted
        }
    }
}

private extension CommandError {
    /// The message without the path in the command's arguments. A subtask is named, the Task itself is not.
    var messageInDialog: String {
        guard case .item(let path, let name, let error) = self else { return localizedDescription }
        let isSubtask = path.contains("subtasks")
        return isSubtask ? "Subtask “\(name)”: \(error.localizedDescription)" : error.localizedDescription
    }
}
