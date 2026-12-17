import Foundation
import Observation
import OrganaiserCore

/// State of one Note's screen: the Note as rendered Markdown, and the form that edits it.
@MainActor
@Observable
final class NoteModel {
    private let commands: CommandLayer
    let noteID: Note.ID

    private(set) var details: NoteDetails?
    private(set) var projects: [Project] = []
    private(set) var isEditing = false
    var title = ""
    var text = ""
    /// The Project key chosen in the form; nil for no Project.
    var projectKey: String?
    /// The last command error, shown at the top of the screen.
    var errorMessage: String?

    init(commands: CommandLayer, noteID: Note.ID) {
        self.commands = commands
        self.noteID = noteID
    }

    func refresh() async {
        do {
            details = try await commands.execute(GetNote(note: noteID), as: .user)
            projects = try await commands.execute(ListProjects(), as: .user)
        } catch {
            details = nil
            errorMessage = error.localizedDescription
        }
    }

    /// Re-queries whenever the Tracker data changes, including changes synced from another device.
    func followUpdates() async {
        for await _ in await commands.updates() {
            await refresh()
        }
    }

    func startEditing() {
        guard let details else { return }
        title = details.note.title
        text = details.note.body
        projectKey = details.project?.key
        errorMessage = nil
        isEditing = true
    }

    func cancelEditing() {
        errorMessage = nil
        isEditing = false
    }

    /// Moves the Note to Trash. Returns whether it succeeded.
    func delete() async -> Bool {
        do {
            _ = try await commands.execute(DeleteNote(note: noteID), as: .user)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// Sends one command per changed part (text, Project) and leaves the form when all succeed.
    func save() async {
        guard let details else { return }
        do {
            if title != details.note.title || text != details.note.body {
                _ = try await commands.execute(EditNote(note: noteID, title: title, body: text), as: .user)
            }
            if projectKey != details.project?.key {
                _ = try await commands.execute(SetNoteProject(note: noteID, projectKey: projectKey), as: .user)
            }
            errorMessage = nil
            isEditing = false
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh()
    }
}
