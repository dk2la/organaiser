import Foundation
import Observation

/// Which Notes the Notes list shows.
public enum NoteFilter: Hashable, Sendable {
    case allNotes
    case withoutProject
    /// The Notes of this Project. Kept by id, so the filter stays when the Project key changes.
    case project(id: Project.ID)

    /// The Project it shows the Notes of.
    public var projectID: Project.ID? {
        if case .project(let id) = self { id } else { nil }
    }
}

/// The Notes screen: the flat list of Notes with its filter, search and marks, and the open Note. Beside the list the
/// open Note is the highlighted one.
@MainActor
@Observable
public final class NoteListModel {
    let commands: CommandLayer

    private var notes: [Note] = []
    /// Whether the Notes are here. Until then there is no telling whether there are any.
    public private(set) var isLoaded = false
    public private(set) var projects: [Project] = []
    /// Another filter clears the marks and leaves a Note that it hides.
    public var filter = NoteFilter.allNotes {
        didSet {
            guard filter != oldValue else { return }
            marks = []
            leavesHiddenNote = true
            _Concurrency.Task { await refresh() }
        }
    }
    public var searchText = "" {
        didSet { if searchText != oldValue { _Concurrency.Task { await refresh() } } }
    }
    /// Whether the field to search in is there.
    public private(set) var isSearching = false
    /// Counts the times the cursor is wanted in the search field.
    public private(set) var searches = 0
    /// The open Note.
    public private(set) var page: NotePageModel?
    /// The last command error, shown above the list.
    public internal(set) var errorMessage: String?
    var marks: Set<Note.ID> = []

    /// Whether a Note is always open beside the list, as on the Mac.
    @ObservationIgnored private let keepsNoteOpen: Bool
    @ObservationIgnored private let pause: Duration
    @ObservationIgnored private var leaving: _Concurrency.Task<Void, Never>?
    /// The Notes that were left with a text that is being saved: what is listed may be older.
    @ObservationIgnored private var unsaved: [Note.ID] = []
    @ObservationIgnored private var leavesHiddenNote = false
    /// What was moved to Trash here, and what of it is seen to be gone: when that comes back with ⌘Z, it is opened.
    @ObservationIgnored var trashed: Set<Note.ID> = []
    @ObservationIgnored private var gone: Set<Note.ID> = []

    /// - Parameter openNote: the Note to start with, if it is still there.
    public init(
        commands: CommandLayer, keepsNoteOpen: Bool, openNote: Note.ID? = nil, filter: NoteFilter = .allNotes,
        pause: Duration = .seconds(1)
    ) {
        self.commands = commands
        self.keepsNoteOpen = keepsNoteOpen
        self.pause = pause
        self.filter = filter
        if let openNote { page = NotePageModel(commands: commands, noteID: openNote, pause: pause) }
        leavesHiddenNote = openNote != nil
    }

    // MARK: The list

    /// The Notes of the list, the open one with what is being typed. A new Note is there from the start, without a
    /// title until something is written.
    public var shownNotes: [Note] {
        guard let page, !page.isGone else { return notes }
        guard let index = notes.firstIndex(where: { $0.id == page.noteID }) else {
            guard page.isNew, searchText.isEmpty, isShown(in: page.project) else { return notes }
            return [Self.typed(in: page, over: Note(id: page.noteID, title: "", createdAt: .now))] + notes
        }
        guard page.isLoaded, page.hasChanges else { return notes }
        var shown = notes
        shown[index] = Self.typed(in: page, over: shown[index])
        return shown
    }

    private static func typed(in page: NotePageModel, over note: Note) -> Note {
        let parts = NoteText.parts(of: page.text)
        var note = note
        note.title = parts?.title ?? ""
        note.body = parts?.body ?? ""
        note.projectID = page.project?.id
        note.updatedAt = .now
        return note
    }

    private func isShown(in project: Project?) -> Bool {
        switch filter {
        case .allNotes: true
        case .withoutProject: project == nil
        case .project(let id): project?.id == id
        }
    }

    /// The Project the list is filtered by, with its current Project key.
    public var filteredProject: Project? { filter.projectID.flatMap { id in projects.first { $0.id == id } } }

    /// The Project a Note belongs to, for its row.
    public func project(of note: Note) -> Project? {
        projects.first { $0.id == note.projectID }
    }

    public func refresh() async {
        do {
            projects = try await commands.execute(ListProjects(), as: .user)
            if filter.projectID != nil, filteredProject == nil {
                filter = .allNotes
                return
            }
            let asked = (filter, searchText)
            let found = try await commands.execute(query, as: .user)
            guard asked == (filter, searchText) else { return }  // They changed meanwhile and ask again themselves.
            let previous = notes
            notes = found
            isLoaded = true
            errorMessage = nil
            marks.formIntersection(notes.map(\.id))
            await page?.refresh()
            if asked == (filter, searchText) { showWhatFits(previous) } else { closeAbandoned(from: previous) }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// After the list changed: a Note that came back from Trash, else the open one, or the first where there is none.
    private func showWhatFits(_ previous: [Note]) {
        let leavesHidden = leavesHiddenNote
        leavesHiddenNote = false
        if let back = takeRestored(), keepsNoteOpen, page?.isWriting != true { return open(back) }
        guard let page else { return show(nil) }
        if leavesHidden, keepsNoteOpen, !page.isWriting, !shownNotes.contains(where: { $0.id == page.noteID }) {
            show(nil)
        } else {
            closeAbandoned(from: previous)
        }
    }

    /// The first of the Notes that went to Trash here and are back now.
    private func takeRestored() -> Note.ID? {
        let listed = notes.map(\.id)
        let back = listed.filter(gone.contains)
        gone = gone.subtracting(back).union(trashed.subtracting(listed))
        trashed.subtract(gone)
        return back.first
    }

    /// Shows the Notes and re-queries whenever the Tracker data changes, including changes synced from another device.
    public func follow() async {
        await commands.follow(ignoring: .besideNotes) { await refresh() }
    }

    private var query: ListNotes {
        let text = searchText.isEmpty ? nil : searchText
        switch filter {
        case .allNotes: return ListNotes(text: text)
        case .withoutProject: return ListNotes(withoutProject: true, text: text)
        case .project: return ListNotes(projectKey: filteredProject?.key, text: text)
        }
    }

    // MARK: Search

    /// `/`: the field to search in, with the cursor.
    public func startSearch() {
        isSearching = true
        searches += 1
    }

    /// Return in the field: on to what was found.
    public func openFirstFound() {
        let shown = shownNotes
        if !shown.contains(where: { $0.id == page?.noteID }), let first = shown.first { open(first.id) }
    }

    /// Escape: all Notes again. Returns whether there was a search.
    @discardableResult
    public func endSearch() -> Bool {
        guard isSearching || !searchText.isEmpty else { return false }
        isSearching = false
        searchText = ""
        return true
    }

    // MARK: Marks

    /// What an action is for: the marked Notes in the order of the list, else the open one.
    public var target: [Note.ID] {
        marks.isEmpty ? [page?.noteID].compactMap(\.self) : shownNotes.map(\.id).filter(marks.contains)
    }

    public var markedCount: Int { marks.count }

    public func isMarked(_ id: Note.ID) -> Bool { marks.contains(id) }

    /// Marks a Note, or takes the mark away.
    public func toggleMark(_ id: Note.ID) {
        guard notes.contains(where: { $0.id == id }) else { return }  // One that is still empty is not there yet.
        if marks.remove(id) == nil { marks.insert(id) }
    }

    /// Returns whether there were any.
    @discardableResult
    public func clearMarks() -> Bool {
        defer { marks = [] }
        return !marks.isEmpty
    }

    // MARK: The open Note

    /// Opens an empty page with the cursor in it. Nothing is stored before something is written.
    public func startNote() {
        endSearch()
        marks = []
        if let page, page.isNew, page.isEmpty, page.project?.id == filteredProject?.id {
            page.putCursorInText()
        } else {
            show(NotePageModel(commands: commands, project: filteredProject, pause: pause))
        }
    }

    public func open(_ id: Note.ID) {
        page?.found.leave()
        guard id != page?.noteID else { return }
        show(storedPage(id))
    }

    /// A click on a row: only this Note is meant now.
    public func choose(_ id: Note.ID) {
        marks = []
        open(id)
    }

    /// Opens a Note that was found elsewhere, also when the filter or the search hides it.
    public func reveal(_ id: Note.ID) {
        endSearch()
        filter = .allNotes
        leavesHiddenNote = false
        choose(id)
    }

    /// Opens the Note so many rows further, up to the ends of the list.
    public func moveHighlight(by step: Int) {
        let shown = shownNotes.map(\.id)
        guard !shown.isEmpty else { return }
        guard let place = shown.firstIndex(where: { $0 == page?.noteID }) else { return open(shown[0]) }
        open(shown[min(max(place + step, 0), shown.count - 1)])
    }

    private func storedPage(_ id: Note.ID) -> NotePageModel {
        guard let note = notes.first(where: { $0.id == id }), !unsaved.contains(id) else {
            return NotePageModel(commands: commands, noteID: id, pause: pause)
        }
        return NotePageModel(commands: commands, note: note, project: project(of: note), pause: pause)
    }

    /// Closes the open Note when it is gone and the user has left its text.
    public func closeAbandoned() { closeAbandoned(from: notes) }

    private func closeAbandoned(from previous: [Note]) {
        if let page, page.isAbandoned { show(neighbor(of: page.noteID, in: previous)) }
    }

    /// Goes back to the list.
    public func close() { show(nil) }

    /// Escape: the cursor leaves the text. A Note without a text is not kept.
    public func leaveText() {
        guard let page else { return }
        if page.isEmpty {
            show(neighbor(of: page.noteID, in: notes))
        } else {
            _Concurrency.Task { await page.endWriting() }
        }
    }

    /// The Note that takes the place of one that goes: the next one that stays, or the one before the last.
    func neighbor(of id: Note.ID, in previous: [Note], without gone: Set<Note.ID> = []) -> NotePageModel? {
        guard keepsNoteOpen, let index = previous.firstIndex(where: { $0.id == id }) else { return nil }
        let left = Set(notes.map(\.id)).subtracting(gone).subtracting([id])
        let next = previous[(index + 1)...].first { left.contains($0.id) }
            ?? previous[..<index].last { left.contains($0.id) }
        return next.map { storedPage($0.id) }
    }

    /// Shows a page, or the first Note where one is always open, and saves the page that is left.
    func show(_ new: NotePageModel?) {
        let old = page
        let first = notes.first { $0.id != old?.noteID }
        page = new ?? (keepsNoteOpen ? first.map { storedPage($0.id) } : nil)
        guard old != nil || page != nil else { return }
        old?.found.leave()
        if let old, old.hasChanges { unsaved.append(old.noteID) }
        leaving = _Concurrency.Task { [previous = leaving, page] in
            await previous?.value
            await old?.saveTexts()
            if let old { unsaved.removeAll { $0 == old.noteID } }
            if let old, old.hasChanges, self.page?.hasChanges != true {
                self.page = old  // It could not be saved: its text must not be lost.
                return
            }
            if let page, page === self.page { await page.refresh() }
        }
    }

    /// Waits until the Note that was left is saved and the open one is loaded.
    func settle() async { await leaving?.value }
}
