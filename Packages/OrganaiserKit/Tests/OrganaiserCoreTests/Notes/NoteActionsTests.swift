import Foundation
@testable import OrganaiserCore
import Testing

/// The keys and the command palette in Notes.
@MainActor
struct NoteActionsTests {
    private let bed = NotesTestbed()

    // MARK: Moving and marking

    @Test func jKAndTheArrowsMoveUpToTheEndsOfTheList() async throws {
        try await bed.write("One", "Two", "Three")
        #expect(bed.open == "One")
        await bed.press(.us("j"))
        #expect(bed.open == "Two")
        await bed.press(.us(.downArrow), .us("j"))
        #expect(bed.open == "Three")
        await bed.press(.us(.upArrow), .russian("k", "л"), .us("k"))
        #expect(bed.open == "One")
    }

    @Test func theNextNoteIsThereWithItsTextAtOnce() async throws {
        try await bed.write("One", "Two", body: "text")
        #expect(bed.actions.press(.us("j"), at: 0))
        #expect(bed.notes.page?.text == "Two\ntext")
        #expect(bed.notes.page?.isLoaded == true)
    }

    @Test func returnPutsTheCursorIntoTheNote() async throws {
        try await bed.write("One")
        #expect(bed.notes.page?.wantsCursor == false)
        await bed.press(.us(.return))
        #expect(bed.notes.page?.wantsCursor == true)
    }

    @Test func xMarksAndEscapeClearsTheMarks() async throws {
        try await bed.write("One", "Two", "Three")
        await bed.press(.us("x"), .us("j"), .us("j"), .us("x"))
        #expect(bed.marked == ["One", "Three"])
        await bed.press(.us("x"))
        #expect(bed.marked == ["One"])
        #expect(await bed.press(.us(.escape)))
        #expect(bed.marked.isEmpty)
        #expect(bed.open == "Three")
    }

    @Test func aClickMeansOnlyThatNote() async throws {
        try await bed.write("One", "Two")
        await bed.press(.us("x"))
        bed.notes.choose(bed.notes.shownNotes[1].id)
        #expect(bed.marked.isEmpty)
        #expect(bed.open == "Two")
    }

    @Test func aNewNoteCannotBeMarkedBeforeSomethingIsWritten() async throws {
        try await bed.write("One")
        bed.notes.startNote()
        await bed.press(.us("x"))
        #expect(bed.notes.markedCount == 0)
    }

    // MARK: Trash

    @Test func trashTakesTheOpenNoteAndHighlightsTheNextOne() async throws {
        try await bed.write("One", "Two", "Three")
        await bed.press(.us("j"), .us(.delete, [.command]))
        #expect(bed.listed == ["One", "Three"])
        #expect(bed.open == "Three")
        #expect(bed.actions.notice == "Note moved to Trash")
        await bed.press(.us(.delete, [.command]))
        #expect(bed.open == "One")
        await bed.press(.us(.delete, [.command]))
        #expect(bed.open == nil)
    }

    @Test func undoBringsBackAllMarkedNotesInOneStepAndOpensThem() async throws {
        try await bed.write("One", "Two", "Three")
        await bed.press(.us("x"), .us("j"), .us("x"), .us(.delete, [.command]))
        #expect(bed.listed == ["Three"])
        #expect(bed.open == "Three")
        #expect(bed.actions.notice == "2 notes moved to Trash")
        #expect(bed.notes.markedCount == 0)
        #expect(try await bed.log().filter { $0 == "delete_notes" }.count == 1)

        await bed.press(.us("z", [.command]))
        #expect(bed.listed == ["One", "Two", "Three"])
        #expect(bed.open == "One")
    }

    @Test func aNewNoteWithoutATextIsJustNotKept() async throws {
        try await bed.write("One")
        bed.notes.startNote()
        await bed.press(.us(.delete, [.command]))
        #expect(bed.open == "One")
        #expect(bed.actions.notice == nil)
        #expect(try await bed.commands.execute(ListTrash(), as: .user).isEmpty)
    }

    @Test func whileTypingTheKeyIsForTheText() async throws {
        try await bed.write("One")
        #expect(await bed.press(.us(.delete, [.command]), target: .text) == false)
        #expect(bed.listed == ["One"])
    }

    // MARK: Project

    @Test func theMarkedNotesMoveToAProjectInOneStep() async throws {
        try await bed.addProjects()
        try await bed.write("One", "Two", "Three")
        await bed.press(.us("x"), .us("j"), .us("x"), .us("m", [.shift, .command]))
        #expect(bed.palette.prompt == "Move to Project…")
        #expect(bed.palette.context == "2 notes")
        #expect(bed.palette.sections.flatMap(\.entries).map(\.title).first == "No Project")
        try await bed.choose("Organaiser")

        #expect(try await bed.commands.execute(ListNotes(projectKey: "ORG"), as: .user).map(\.title) == ["One", "Two"])
        #expect(bed.listed == ["One", "Two", "Three"])
        #expect(bed.marked == ["One", "Two"])
        #expect(bed.actions.notice == "Moved to ORG")
        #expect(try await bed.log().first == "set_notes_project")

        await bed.press(.us("z", [.command]))
        #expect(try await bed.commands.execute(ListNotes(projectKey: "ORG"), as: .user).isEmpty)
    }

    @Test func aNoteMovedOutOfTheFilterStaysOpen() async throws {
        try await bed.addProjects()
        try await bed.write("One", "Two", in: "ORG")
        let project = try #require(bed.notes.projects.first { $0.key == "ORG" })
        bed.notes.filter = .project(id: project.id)
        await bed.refresh()
        await bed.press(.us("m", [.shift, .command]))
        #expect(bed.palette.context == nil)
        try await bed.choose("No Project")
        #expect(bed.actions.notice == "Removed from Project")
        #expect(bed.listed == ["Two"])
        #expect(bed.open == "One")
        await bed.press(.us("j"))
        #expect(bed.open == "Two")
    }

    @Test func theProjectCanBeChosenWhileTyping() async throws {
        try await bed.addProjects()
        try await bed.write("One")
        bed.notes.page?.beginWriting()
        bed.notes.page?.type("One\nmore")
        #expect(await bed.press(.us("m", [.shift, .command]), target: .text))
        try await bed.choose("Organaiser")
        let note = try await bed.commands.execute(ListNotes(projectKey: "ORG"), as: .user).first
        #expect(note?.body == "more")
    }

    // MARK: Filter and search

    @Test func fFiltersByProjectForTheSidebarToo() async throws {
        try await bed.addProjects()
        try await bed.write("Home", in: "HOME")
        try await bed.write("Loose")
        await bed.press(.us("x"), .us("f"))
        try await bed.choose("Flat renovation")
        #expect(bed.listed == ["Home"])
        #expect(bed.open == "Home")
        #expect(bed.notes.markedCount == 0)
        #expect(bed.actions.navigator.noteProject == bed.notes.filteredProject?.id)

        await bed.press(.us("f"))
        try await bed.choose("No Project")
        #expect(bed.listed == ["Loose"])
        #expect(bed.actions.navigator.noteFilter == .withoutProject)
        await bed.press(.us("f"))
        try await bed.choose("All Notes")
        #expect(bed.listed == ["Loose", "Home"])
        #expect(bed.open == "Loose")
    }

    @Test func slashSearchesAndEscapeShowsAllAgain() async throws {
        try await bed.write("Garden", "Kitchen", "Kite")
        await bed.press(.us("/"))
        #expect(bed.notes.isSearching)
        bed.notes.searchText = "kit"
        await bed.settle()
        #expect(bed.listed == ["Kitchen", "Kite"])
        #expect(bed.open == "Garden")
        bed.notes.openFirstFound()
        #expect(bed.open == "Kitchen")
        await bed.press(.us(.escape))
        #expect(!bed.notes.isSearching)
        #expect(bed.listed.count == 3)
        #expect(bed.open == "Kitchen")
    }

    @Test func aNoteFoundElsewhereIsOpenedAlsoWhenTheFilterHidesIt() async throws {
        try await bed.addProjects()
        try await bed.write("Home", in: "HOME")
        try await bed.write("Loose")
        let id = try #require(bed.notes.shownNotes.first { $0.title == "Loose" }?.id)
        bed.notes.filter = .project(id: try #require(bed.notes.projects.first { $0.key == "HOME" }).id)
        await bed.settle()
        #expect(bed.open == "Home")
        bed.notes.reveal(id)
        await bed.settle()
        #expect(bed.open == "Loose")
        #expect(bed.notes.filter == .allNotes)
    }

    // MARK: The palette

    @Test func thePaletteNamesTheNoteOrHowManyThereAre() async throws {
        try await bed.write("One", "Two")
        await bed.press(.us("k", [.command]))
        bed.actions.perform(.commandPalette)
        #expect(bed.palette.context == "One")
        #expect(bed.palette.sections.first?.title == "This note")
        #expect(bed.palette.sections.first?.entries.map(\.title)
            == ["Move to Project…", "Find Tasks and Events", "Move to Trash"])
        #expect(bed.palette.sections.first?.entries.map(\.keys) == ["⇧⌘M", "⌘↩", "⌘⌫"])
        bed.palette.close()
        await bed.press(.us("x"), .us("j"), .us("x"))
        bed.actions.perform(.commandPalette)
        #expect(bed.palette.context == "2 notes")
        #expect(bed.palette.sections.first?.title == "2 notes")
        try await bed.choose("Move to Trash")
        #expect(bed.listed.isEmpty)
    }

    @Test(arguments: [AppAction.commandPalette, .quickEntry, .showShortcuts, .newProject])
    func escapeClosesThePanelOverTheNotesBeforeAnythingElse(panel: AppAction) async throws {
        try await bed.write("One")
        await bed.press(.us("x"))
        bed.actions.perform(panel)
        #expect(bed.actions.overlay != nil)
        await bed.press(.us(.escape))
        #expect(bed.actions.overlay == nil)
        #expect(bed.marked == ["One"])
        await bed.press(.us(.escape))
        #expect(bed.marked.isEmpty)
    }

    @Test func thePaletteAsksForTheProject() async throws {
        try await bed.addProjects()
        try await bed.write("One")
        bed.actions.perform(.commandPalette)
        try await bed.choose("Move to Project…")
        try await bed.choose("Organaiser")
        #expect(try await bed.commands.execute(ListNotes(projectKey: "ORG"), as: .user).count == 1)
    }

    @Test func withoutNotesThereIsNothingToActOn() async throws {
        #expect(bed.screen.itemActions.isEmpty)
        #expect(bed.screen.subjectName == nil)
        #expect(await bed.press(.us(.delete, [.command])))
        #expect(bed.actions.notice == nil)
    }
}
