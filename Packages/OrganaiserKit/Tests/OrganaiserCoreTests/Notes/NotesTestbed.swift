import Foundation
@testable import OrganaiserCore
import Testing

/// The Notes screen of the Mac without its views: the list, the open Note, the keys and the command palette.
@MainActor
struct NotesTestbed {
    let capture: CaptureTestbed
    let actions: TaskActionsModel
    let notes: NoteListModel
    let screen: NoteActions

    var commands: CommandLayer { capture.commands }
    var palette: CommandPaletteModel { actions.palette }
    var open: String? { notes.page.map { NoteText.parts(of: $0.text)?.title ?? "" } }
    var listed: [String] { notes.shownNotes.map(\.title) }
    var marked: [String] { notes.shownNotes.filter { notes.isMarked($0.id) }.map(\.title) }

    init(
        llm: FakeCaptureLLM = FakeCaptureLLM(replies: []),
        calendar: InMemoryCalendarStore = InMemoryCalendarStore(calendars: [.home])
    ) {
        capture = CaptureTestbed(llm: llm, calendar: calendar)
        actions = TaskActionsModel(tracker: TrackerModel(commands: capture.commands))
        notes = NoteListModel(commands: capture.commands, keepsNoteOpen: true, pause: .seconds(600))
        screen = NoteActions(notes: notes, actions: actions)
        actions.screen = screen
        actions.navigator.show(.notes)
    }

    /// Writes Notes that are listed in this order, with the first one open.
    func write(_ titles: String..., body: String = "", in project: String? = nil) async throws {
        for title in titles.reversed() {
            capture.clock.advance(by: 60)
            _ = try await commands.execute(CreateNote(title: title, body: body, projectKey: project), as: .user)
        }
        await refresh()
        notes.moveHighlight(by: -titles.count)
        await settle()
    }

    func addProjects() async throws {
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(CreateProject(name: "Flat renovation", key: "HOME"), as: .user)
        await refresh()
    }

    /// What the screen does by itself when the Tracker data changed.
    func refresh() async {
        await notes.refresh()
        await notes.settle()
    }

    func settle() async {
        await screen.settle()
        await refresh()
    }

    /// Presses keys one after the other and returns whether the last one was taken.
    @discardableResult
    func press(_ keys: PressedKey..., target: TaskActionsModel.KeyTarget = .screen) async -> Bool {
        var handled = false
        for key in keys {
            handled = actions.press(key, target: target, at: 0)
            await settle()
        }
        return handled
    }

    /// Chooses an entry of the open palette by its title.
    func choose(_ title: String) async throws {
        let entries = palette.sections.flatMap(\.entries)
        await palette.choose(try #require(entries.first { $0.title == title }).id)
        await settle()
    }

    func log() async throws -> [String] {
        try await commands.execute(ListActivityLog(), as: .user).map(\.commandName)
    }
}
