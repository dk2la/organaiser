import Foundation
import Observation

/// An open Note that the user writes in: one text whose first line is the title. It saves itself after a short pause
/// and when the user leaves the text, the Note or the app. A new Note is stored with its first word, and one that is
/// left empty is not kept.
@MainActor
@Observable
public final class NotePageModel: SavesTypedTexts {
    public let commands: CommandLayer
    public let noteID: Note.ID
    /// Whether the page was opened to write a new Note.
    public let isNew: Bool

    public private(set) var text = ""
    /// The Project of the Note, or the one a new Note will go into.
    public private(set) var project: Project?
    public private(set) var projects: [Project] = []
    /// The Tasks and Events found in the text.
    public let found: NoteFindingsModel
    /// What was said, if the Note was dictated.
    public let dictation: NoteDictationModel
    /// Whether the text is here, so that the user can write.
    public private(set) var isLoaded: Bool
    /// Whether the Note went to Trash or was deleted.
    public private(set) var isGone = false
    /// The view is to put the cursor at the end of the text, and says so with `cursorIsPlaced()`.
    public private(set) var wantsCursor: Bool
    public private(set) var errorMessage: String?

    /// The text as it was last loaded or saved.
    private var savedText = ""
    /// Whether the cursor is in the text.
    public private(set) var isWriting = false
    /// What someone else made of the Note while the user was writing.
    private var other: Other?
    private var stretch = Stretch()
    /// Whether there is a stored Note, unlike a new one without a text.
    private(set) var isStored: Bool

    @ObservationIgnored private let pause: Duration
    @ObservationIgnored private var pausing: _Concurrency.Task<Void, Never>?
    @ObservationIgnored private var lastSave: _Concurrency.Task<Void, Never>?
    /// Saves started so far, and those still running: what was read meanwhile may be older than the text.
    @ObservationIgnored private var startedSaves = 0
    @ObservationIgnored private var runningSaves = 0

    private struct Other {
        var text: String
        /// Whether it is still what is stored; the user's next words replace it.
        var isStored = true
    }

    /// From the first word until the user leaves the text: one entry in the Activity log.
    private final class Stretch {
        var id = UUID()
    }

    /// Opens a stored Note.
    public init(commands: CommandLayer, noteID: Note.ID, pause: Duration = .seconds(1)) {
        self.commands = commands
        self.noteID = noteID
        self.pause = pause
        found = NoteFindingsModel(commands: commands, noteID: noteID)
        dictation = NoteDictationModel(commands: commands, noteID: noteID)
        (isNew, isStored, isLoaded, wantsCursor) = (false, true, false, false)
    }

    /// Opens a stored Note that was read just now, so that its text is there at once.
    convenience init(commands: CommandLayer, note: Note, project: Project?, pause: Duration) {
        self.init(commands: commands, noteID: note.id, pause: pause)
        self.project = project
        show(NoteText.text(of: note))
        isLoaded = true
    }

    /// Opens an empty page for a new Note.
    public init(commands: CommandLayer, project: Project? = nil, pause: Duration = .seconds(1)) {
        self.commands = commands
        self.project = project
        self.pause = pause
        noteID = UUID()
        found = NoteFindingsModel(commands: commands, noteID: noteID)
        dictation = NoteDictationModel(commands: commands, noteID: noteID)
        (isNew, isStored, isLoaded, wantsCursor) = (true, false, true, true)
    }

    public var isEmpty: Bool { NoteText.parts(of: text) == nil }
    /// The title and the text under it, as the Note is listed.
    public var title: String { NoteText.parts(of: text)?.title ?? "" }
    public var body: String { NoteText.parts(of: text)?.body ?? "" }
    var hasChanges: Bool { text != savedText }
    /// Whether someone else changed the Note while the user was writing.
    public var changedElsewhere: Bool { other != nil }
    /// Whether the Note is gone and the user is not in the middle of writing, which would bring it back.
    public var isAbandoned: Bool { isGone && !isWriting && !hasChanges }

    // MARK: Writing

    /// Puts the cursor at the end of the text; one that is in the text already stays where it is.
    public func putCursorInText() {
        if !isWriting { wantsCursor = true }
    }

    public func cursorIsPlaced() { wantsCursor = false }

    /// The cursor is in the text, and so are the keys.
    public func beginWriting() {
        isWriting = true
        found.leave()
    }

    /// The user changed the text.
    public func type(_ text: String) {
        guard text != self.text else { return }
        self.text = text
        pausing?.cancel()
        pausing = _Concurrency.Task { [weak self, pause] in
            try? await _Concurrency.Task.sleep(for: pause)
            guard !_Concurrency.Task.isCancelled else { return }
            self?.pausing = nil  // From here on it saves; typing on must not cancel that.
            guard let self, !isEmpty else { return }  // The user may go on.
            await save().value
        }
    }

    /// The cursor left the text, which ends the stretch of writing. A text that is empty may still be filled.
    public func endWriting() async {
        isWriting = false
        guard !isEmpty else { return }
        let save = save()
        stretch = Stretch()
        await save.value
        guard !isWriting else { return }
        guard let other, other.isStored, !hasChanges else { return }
        show(other.text)
        self.other = nil
    }

    /// Replaces the user's text with what someone else wrote meanwhile.
    public func takeOtherVersion() {
        guard let other else { return }
        self.other = nil
        if other.isStored { show(other.text) } else { type(other.text) }
    }

    private func show(_ stored: String) {
        pausing?.cancel()
        text = stored
        savedText = stored
    }

    // MARK: Saving

    /// As the user leaves the app for a moment, which may end meanwhile. The stretch of writing goes on.
    public func saveChangedTexts() async { await save().value }

    /// As the Note closes. An empty one is not kept.
    public func saveTexts() async {
        await found.saveEdit()
        await endWriting()
        await save().value
    }

    public var unsavedCommands: [any Command] {
        // One that is still running is waited for by saving the same again.
        hasChanges || runningSaves > 0 ? [command(in: stretch)] : []
    }

    private func command(in stretch: Stretch) -> WriteNote {
        WriteNote(note: noteID, text: text, projectID: project?.id, stretch: stretch.id)
    }

    /// Saves run one after the other, each with the text there is by then.
    private func save() -> _Concurrency.Task<Void, Never> {
        pausing?.cancel()
        pausing = nil
        let task = _Concurrency.Task { [previous = lastSave, stretch] in
            await previous?.value
            await store(in: stretch)
        }
        lastSave = task
        return task
    }

    private func store(in stretch: Stretch) async {
        guard hasChanges else { return }
        let before = savedText
        let command = command(in: stretch)
        savedText = text
        startedSaves += 1
        runningSaves += 1
        do {
            let written = try await commands.execute(command, as: .user)
            stretch.id = written.stretch
            isStored = written.note != nil
            other?.isStored = false
            errorMessage = nil
        } catch {
            savedText = before
            errorMessage = error.localizedDescription
        }
        runningSaves -= 1
        await refresh()
    }

    // MARK: The stored Note

    public func refresh() async {
        let saves = startedSaves
        do {
            projects = try await commands.execute(ListProjects(), as: .user)
            let details = try await commands.execute(GetNote(note: noteID), as: .user)
            guard runningSaves == 0, saves == startedSaves else { return }  // The save refreshes when it is done.
            isGone = false
            isStored = true
            project = details.project
            receive(details.note)
            isLoaded = true
        } catch .notFound, .inTrash {
            guard runningSaves == 0, saves == startedSaves else { return }
            isGone = isStored
        } catch {
            errorMessage = error.localizedDescription
        }
        guard isStored else { return }
        await dictation.refresh()
        await found.refresh()
    }

    /// Shows the Note and re-queries whenever the Tracker data changes, including changes synced from another device.
    public func follow() async {
        await commands.follow { await refresh() }
    }

    /// Takes over the stored text, unless the user is in the middle of writing.
    private func receive(_ note: Note) {
        let saved = NoteText.parts(of: savedText)
        if let saved, saved.title == note.title, saved.body == note.body {
            // Someone took their change back.
            if other?.isStored == true { other = nil }
            return
        }
        let stored = NoteText.text(of: note)
        if isLoaded, isWriting || hasChanges { other = Other(text: stored) } else { show(stored) }
    }

    /// Looks for Tasks and Events in what is written by now. Returns nil while it is looking already.
    @discardableResult
    public func find() async -> NoteFindingsModel.Outcome? {
        if !isLoaded { await refresh() }
        await saveTexts()
        if isEmpty { return .nothing }
        return hasChanges ? .failed : await found.find()  // The page says why it could not be saved.
    }

    /// Goes on with a dictation whose text could not be written down or cleaned up. What was written since stays.
    public func finishDictation() async {
        await saveChangedTexts()
        if !hasChanges { await dictation.tryAgain() }
    }

    /// Puts the Note into a Project, or takes it out of its Project.
    public func setProject(key: String?) async {
        await saveChangedTexts()
        guard isStored else {
            project = projects.first { $0.key == key }
            return
        }
        do {
            _ = try await commands.execute(SetNoteProject(note: noteID, projectKey: key), as: .user)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh()
    }

    /// Moves the Note to Trash with everything written so far; a new one that is still empty is just not kept. Returns
    /// whether it succeeded.
    public func delete() async -> Bool {
        await saveTexts()
        guard isStored else { return true }
        do {
            _ = try await commands.execute(DeleteNote(note: noteID), as: .user)
            isGone = true
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
