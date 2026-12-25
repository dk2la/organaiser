import Foundation
import Observation

/// Which Notes the Notes list shows.
public enum NoteFilter: Hashable, Sendable {
    case allNotes
    case withoutProject
    /// The Notes of this Project. Kept by id, so the filter stays when the Project key changes.
    case project(id: Project.ID)
}

/// The Notes screen: the flat list of Notes with its filter and search, and the open Note.
@MainActor
@Observable
public final class NoteListModel {
    private let commands: CommandLayer

    private var notes: [Note] = []
    public private(set) var projects: [Project] = []
    public var filter = NoteFilter.allNotes {
        didSet { _Concurrency.Task { await refresh() } }
    }
    public var searchText = "" {
        didSet { _Concurrency.Task { await refresh() } }
    }
    /// The open Note.
    public private(set) var page: NotePageModel?
    /// The last command error, shown above the list.
    public private(set) var errorMessage: String?

    /// Whether a Note is always open beside the list, as on the Mac.
    @ObservationIgnored private let keepsNoteOpen: Bool
    @ObservationIgnored private let pause: Duration
    @ObservationIgnored private var leaving: _Concurrency.Task<Void, Never>?

    public init(commands: CommandLayer, keepsNoteOpen: Bool, pause: Duration = .seconds(1)) {
        self.commands = commands
        self.keepsNoteOpen = keepsNoteOpen
        self.pause = pause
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
    private var filteredProject: Project? {
        guard case .project(let id) = filter else { return nil }
        return projects.first { $0.id == id }
    }

    /// The Project a Note belongs to, for its row.
    public func project(of note: Note) -> Project? {
        projects.first { $0.id == note.projectID }
    }

    public func refresh() async {
        do {
            projects = try await commands.execute(ListProjects(), as: .user)
            if case .project = filter, filteredProject == nil {
                filter = .allNotes
                return
            }
            let previous = notes
            notes = try await commands.execute(query, as: .user)
            await page?.refresh()
            if page == nil { show(nil) } else { closeAbandoned(from: previous) }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Shows the Notes and re-queries whenever the Tracker data changes, including changes synced from another device.
    public func follow() async {
        await commands.follow { await refresh() }
    }

    private var query: ListNotes {
        let text = searchText.isEmpty ? nil : searchText
        switch filter {
        case .allNotes: return ListNotes(text: text)
        case .withoutProject: return ListNotes(withoutProject: true, text: text)
        case .project: return ListNotes(projectKey: filteredProject?.key, text: text)
        }
    }

    // MARK: The open Note

    /// Opens an empty page with the cursor in it. Nothing is stored before something is written.
    public func startNote() {
        if let page, page.isNew, page.isEmpty, page.project?.id == filteredProject?.id {
            page.putCursorInText()
        } else {
            show(NotePageModel(commands: commands, project: filteredProject, pause: pause))
        }
    }

    public func open(_ id: Note.ID) {
        guard id != page?.noteID else { return }
        show(storedPage(id))
    }

    private func storedPage(_ id: Note.ID) -> NotePageModel {
        NotePageModel(commands: commands, noteID: id, pause: pause)
    }

    /// Closes the open Note when it is gone and the user has left its text.
    public func closeAbandoned() { closeAbandoned(from: notes) }

    private func closeAbandoned(from notes: [Note]) {
        if let page, page.isAbandoned { show(neighbor(of: page.noteID, in: notes)) }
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

    /// Moves a Note to Trash, the open one with everything written so far.
    public func delete(_ id: Note.ID) async {
        let previous = notes
        if let page, page.noteID == id {
            guard await page.delete() else { return }  // The page shows the error.
            if self.page === page { show(neighbor(of: id, in: previous)) }
        } else {
            do {
                _ = try await commands.execute(DeleteNote(note: id), as: .user)
                errorMessage = nil
            } catch {
                errorMessage = error.localizedDescription
            }
        }
        await refresh()
    }

    /// The Note that takes the place of one that goes: the next one, or the one before the last.
    private func neighbor(of id: Note.ID, in notes: [Note]) -> NotePageModel? {
        guard keepsNoteOpen, let index = notes.firstIndex(where: { $0.id == id }) else { return nil }
        let next = notes[(index + 1)...].first ?? notes[..<index].last
        return next.map { storedPage($0.id) }
    }

    /// Shows a page, or the first Note where one is always open, and saves the page that is left.
    private func show(_ new: NotePageModel?) {
        let old = page
        let first = notes.first { $0.id != old?.noteID }
        page = new ?? (keepsNoteOpen ? first.map { storedPage($0.id) } : nil)
        guard old != nil || page != nil else { return }
        leaving = _Concurrency.Task { [previous = leaving, page] in
            await previous?.value
            await old?.saveTexts()
            if let old, old.hasChanges, self.page?.hasChanges != true {
                self.page = old  // It could not be saved: its text must not be lost.
                return
            }
            if let page, !page.isLoaded { await page.refresh() }
        }
    }

    /// Waits until the Note that was left is saved and the open one is loaded.
    func settle() async { await leaving?.value }
}
