/// What the keys and the command palette do in Notes: for the marked Notes, else for the open one, which is the
/// highlighted row of the list. While the keys are for what was found in the Note, they go through its rows instead.
@MainActor
public final class NoteActions: ScreenActions {
    public let notes: NoteListModel
    private let actions: TaskActionsModel
    private var finding: _Concurrency.Task<Void, Never>?

    public init(notes: NoteListModel, actions: TaskActionsModel) {
        self.notes = notes
        self.actions = actions
    }

    // MARK: For the palette

    public var area: Area { .notes }

    public var subjectName: String? {
        if notes.markedCount > 0 { return countOfNotes(notes.markedCount) }
        return notes.page.map { NoteText.parts(of: $0.text)?.title ?? AppAction.newNote.title }
    }

    public var itemsTitle: String { notes.markedCount > 0 ? countOfNotes(notes.markedCount) : "This note" }

    public var itemActions: [AppAction] {
        guard !notes.target.isEmpty else { return [] }
        return [.moveToProject, .findTasks] + dictationActions + [.moveToTrash]
    }

    /// For the open Note alone, if it was dictated.
    private var dictationActions: [AppAction] {
        guard notes.markedCount == 0, let dictation = notes.page?.dictation, dictation.transcript != nil
        else { return [] }
        return dictation.canCleanUp ? [.showTranscript, .cleanUpText] : [.showTranscript]
    }

    public var screenActions: [AppAction] { [.addFilter] }

    public var actionsWhileTyping: Set<AppAction> { [.moveToProject, .findTasks] }

    private func countOfNotes(_ count: Int) -> String { count == 1 ? "1 note" : "\(count) notes" }

    // MARK: Doing

    public func perform(_ action: AppAction) -> Bool {
        if let found = notes.page?.found, found.isActive {
            if found.editedID != nil, performInFields(action, of: found) { return true }
            if perform(action, in: found) { return true }
        }
        return performInList(action) || performOnTarget(action)
    }

    private func performInList(_ action: AppAction) -> Bool {
        switch action {
        case .highlightPrevious: notes.moveHighlight(by: -1)
        case .highlightNext: notes.moveHighlight(by: 1)
        case .openTask: notes.page?.putCursorInText()
        case .toggleSelection: notes.page.map { notes.toggleMark($0.noteID) }
        case .clearSelection:
            if notes.page?.dictation.hideTranscript() != true, !notes.clearMarks() { notes.endSearch() }
        case .search: notes.startSearch()
        case .addFilter: pickFilter()
        default: return false
        }
        return true
    }

    private func performOnTarget(_ action: AppAction) -> Bool {
        switch action {
        case .moveToProject: pickProject()
        case .moveToTrash: moveToTrash()
        case .findTasks: find()
        case .showTranscript: notes.page?.dictation.showTranscript()
        case .cleanUpText: finishDictation()
        default: return false
        }
        return true
    }

    /// The keys for the rows under the Note. Any other action is for the Note.
    private func perform(_ action: AppAction, in found: NoteFindingsModel) -> Bool {
        switch action {
        case .highlightPrevious: found.moveHighlight(by: -1)
        case .highlightNext: found.moveHighlight(by: 1)
        case .openTask:
            // What is highlighted by the time the ones before are added.
            actions.enqueue { [weak self] in
                guard let row = found.rows.first(where: { $0.id == found.highlightedID }) else { return }
                if row.isAdded { await self?.open(row) } else { await found.add(row.id) }
            }
        case .findTasks: addAll(found)
        case .clearSelection: found.leave()
        default: return false
        }
        return true
    }

    /// The same while the fields of a row are open and the cursor is not in them.
    private func performInFields(_ action: AppAction, of found: NoteFindingsModel) -> Bool {
        switch action {
        case .highlightPrevious, .highlightNext: break  // Not away from them.
        case .openTask: actions.enqueue { await found.saveEdit() }
        case .clearSelection: found.cancelEdit()
        default: return false
        }
        return true
    }

    /// Everything that was found and is not added yet.
    public func addAll(_ found: NoteFindingsModel) {
        actions.enqueue { [actions] in if await found.addAll() { actions.notice = "All added" } }
    }

    /// Opens what a row was added as.
    public func open(_ row: NoteFindingsModel.Row) async {
        switch row.item {
        case .task(let id, _)?: actions.navigator.open(task: id)
        case .event(_, let title)?:
            if let event = await notes.page?.found.event(of: row) {
                actions.navigator.perform(.showEvent(event))
            } else {
                actions.notice = "“\(title)” is no longer in your calendars."
            }
        case .note(let id, _)?: actions.navigator.open(note: id)
        case .project(let id, _)?:
            actions.tracker.open(.project(id))
            actions.navigator.show(.tracker)
        case nil: break
        }
    }

    /// The open Note, or what the user points at.
    public func moveToTrash(_ ids: [Note.ID]? = nil) {
        let ids = ids ?? notes.target
        guard !ids.isEmpty else { return }
        change(with: [DeleteNote.name, DeleteNotes.name]) { [self] in
            switch await notes.moveToTrash(ids) {
            case 0: nil
            case 1: "Note moved to Trash"
            case let count: "\(countOfNotes(count)) moved to Trash"
            }
        }
    }

    /// Changes Notes and says what it did, with Undo when the change is in the Activity log: a Note without a text is
    /// not stored yet, and there is nothing to take back.
    /// - Parameters:
    ///   - commands: the names of the commands that make the change.
    ///   - work: returns what to say; nil when nothing was changed.
    private func change(with commands: Set<String>, _ work: @escaping @MainActor () async -> String?) {
        actions.enqueue { [actions] in
            let last = await actions.latestEntry { commands.contains($0.commandName) }
            guard let text = await work() else { return }
            let entry = await actions.latestEntry { commands.contains($0.commandName) }
            actions.showToast(text, undoing: entry == last ? nil : entry)
        }
    }

    /// Looks through the Notes the action is for, or the ones the user points at.
    public func find(in ids: [Note.ID]? = nil) {
        let ids = ids ?? notes.target
        guard !ids.isEmpty else { return }
        // It takes a while: other changes do not wait for it.
        finding = _Concurrency.Task { [self] in
            if let message = await notes.find(in: ids) { actions.notice = message }
        }
    }

    /// Tries again what failed after the open Note was dictated.
    public func finishDictation() {
        // It takes a while, as the search does.
        finding = _Concurrency.Task { [notes] in await notes.page?.finishDictation() }
    }

    // MARK: Choosing in the palette

    public func pickProject(for ids: [Note.ID]? = nil) {
        let ids = ids ?? notes.target
        guard !ids.isEmpty else { return }
        let current = Set(ids.map { id in
            notes.page?.noteID == id ? notes.page?.project?.id : notes.shownNotes.first { $0.id == id }?.projectID
        })
        pick(.moveToProject, for: ids.count > 1 ? countOfNotes(ids.count) : nil, others: [.withoutProject]) { filter in
            current == [filter.projectID]
        } choose: { [self] filter in
            let project = notes.projects.first { $0.id == filter.projectID }
            change(with: [SetNoteProject.name, SetNotesProject.name]) { [self] in
                guard await notes.setProject(ids, key: project?.key) else { return nil }
                return project.map { "Moved to \($0.key)" } ?? "Removed from Project"
            }
        }
    }

    private func pickFilter() {
        pick(.addFilter, others: [.allNotes, .withoutProject]) { [notes] in $0 == notes.filter } choose: { [self] in
            actions.navigator.noteFilter = $0
            notes.filter = $0
        }
    }

    /// Lets the user choose `others` or a Project.
    private func pick(
        _ action: AppAction, for context: String? = nil, others: [NoteFilter], isCurrent: (NoteFilter) -> Bool,
        choose: @escaping @MainActor (NoteFilter) -> Void
    ) {
        let projects = Dictionary(uniqueKeysWithValues: notes.projects.map { ($0.id, $0) })
        let filters = others + notes.projects.map { .project(id: $0.id) }
        let options = filters.enumerated().map { index, filter in
            let project = filter.projectID.flatMap { projects[$0] }
            return CommandPaletteModel.Option(
                id: String(index), title: project?.name ?? (filter == .allNotes ? "All Notes" : "No Project"),
                detail: project?.key, systemImage: filter == .allNotes ? "note.text" : "folder",
                isCurrent: isCurrent(filter))
        }
        actions.palette.pick(action.title, for: context, from: options) { id in
            if let index = Int(id) { choose(filters[index]) }
        }
    }

    /// Waits until everything is done.
    func settle() async {
        await actions.settle()
        await finding?.value
        await notes.settle()
    }
}
