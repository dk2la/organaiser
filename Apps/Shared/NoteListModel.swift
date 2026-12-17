import Observation
import OrganaiserCore

/// Which Notes the Notes list shows.
enum NoteFilter: Hashable {
    case allNotes
    case withoutProject
    /// The Notes of this Project. Kept by id, so the filter stays when the Project key changes.
    case project(id: Project.ID)
}

/// State of the Notes screen: the flat list of Notes, its filter and search, and creating a Note.
@MainActor
@Observable
final class NoteListModel {
    let commands: CommandLayer

    private(set) var notes: [Note] = []
    private(set) var projects: [Project] = []
    var filter = NoteFilter.allNotes {
        didSet { _Concurrency.Task { await refresh() } }
    }
    var searchText = "" {
        didSet { _Concurrency.Task { await refresh() } }
    }
    var newNoteTitle = ""
    /// The Note just created, which the screen opens.
    var openedNoteID: Note.ID?
    /// The last command error, shown above the list.
    var errorMessage: String?

    init(commands: CommandLayer) {
        self.commands = commands
    }

    /// The Project key new Notes go into: the filtered Project, if any.
    var newNoteProjectKey: String? {
        filteredProject?.key
    }

    /// The Project the list is filtered by, with its current Project key.
    private var filteredProject: Project? {
        guard case .project(let id) = filter else { return nil }
        return projects.first { $0.id == id }
    }

    func refresh() async {
        do {
            projects = try await commands.execute(ListProjects(), as: .user)
            if case .project = filter, filteredProject == nil {
                filter = .allNotes
                return
            }
            notes = try await commands.execute(query, as: .user)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Re-queries whenever the Tracker data changes, including changes synced from another device.
    func followUpdates() async {
        for await _ in await commands.updates() {
            await refresh()
        }
    }

    func createNote() async {
        do {
            let note = try await commands.execute(
                CreateNote(title: newNoteTitle, projectKey: newNoteProjectKey), as: .user)
            newNoteTitle = ""
            errorMessage = nil
            openedNoteID = note.id
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh()
    }

    /// Moves a Note to Trash.
    func delete(_ note: Note) async {
        do {
            _ = try await commands.execute(DeleteNote(note: note.id), as: .user)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh()
    }

    /// The Project a Note belongs to, for its row.
    func project(of note: Note) -> Project? {
        projects.first { $0.id == note.projectID }
    }

    private var query: ListNotes {
        let text = searchText.isEmpty ? nil : searchText
        switch filter {
        case .allNotes: return ListNotes(text: text)
        case .withoutProject: return ListNotes(withoutProject: true, text: text)
        case .project: return ListNotes(projectKey: filteredProject?.key, text: text)
        }
    }
}
