import Foundation
@testable import OrganaiserCore
import Testing

/// The panels over the window and the message at its bottom.
@MainActor
struct OverlayTests {
    private let screen = TaskActionsTestbed()
    private var actions: TaskActionsModel { screen.actions }

    @Test func onlyOnePanelIsOpenAtATime() async throws {
        await screen.open(.allTasks)
        await screen.press(.us("q"))
        #expect(actions.overlay == .quickEntry)
        actions.perform(.commandPalette)
        #expect(actions.overlay == .palette)
        #expect(!actions.quickEntry.isOpen)
        actions.perform(.commandPalette)
        #expect(actions.overlay == nil)
        actions.startNewProject()
        #expect(actions.overlay == .newProject)
        actions.perform(.showShortcuts)
        #expect(actions.overlay == .shortcuts)
        #expect(actions.newProject == nil)
        actions.perform(.newTask)
        #expect(actions.overlay == nil)
        #expect(actions.newTask != nil)
        actions.perform(.quickEntry)  // The dialog for a new Task stands over everything.
        #expect(actions.overlay == nil)
    }

    @Test(arguments: Area.allCases)
    func theKeysForEveryScreenWorkOnEveryScreen(area: Area) async {
        for (key, place) in [(USKey("n"), Area.notes), ("c", .calendar), ("t", .tracker)] {
            screen.navigator.show(area)
            #expect(await screen.press(.us("g")))
            #expect(await screen.press(.us(key)))
            #expect(screen.navigator.selectedArea == place)
        }
        screen.navigator.show(area)
        #expect(await screen.press(.us("q")))
        #expect(actions.overlay == .quickEntry)
        #expect(await screen.press(.us(.escape)))
        #expect(actions.overlay == nil)
        #expect(!actions.press(.us("q"), target: .text, at: 0))
    }

    @Test func cCreatesWhatTheScreenIsFor() async {
        screen.navigator.show(.notes)
        await screen.press(.us("c"))
        #expect(screen.navigator.take(.newNote))
        screen.navigator.show(.calendar)
        await screen.press(.us("c"))
        #expect(actions.overlay == .quickEntry)
        #expect(actions.quickEntry.purpose == .event)
        actions.closeOverlay()
        screen.navigator.show(.trash)
        await screen.press(.us("c"))
        #expect(actions.newTask != nil)
    }

    @Test func aNewEventFromAnotherScreenIsWrittenInTheCalendar() {
        screen.navigator.show(.notes)
        actions.perform(.newEvent)
        #expect(screen.navigator.selectedArea == .calendar)
        #expect(actions.quickEntry.isOpen && actions.quickEntry.purpose == .event)
    }

    @Test func goingToTheNotesShowsAllOfThem() async {
        screen.navigator.show(.notes)
        screen.navigator.noteProject = UUID()
        await screen.press(.us("g"), .us("n"))
        #expect(screen.navigator.noteProject == nil)
    }

    // MARK: The message

    @Test func undoRunsWhatTheMessageOffersOnEveryScreenButOnlyOnce() async {
        var undone = 0
        for area in Area.allCases {
            screen.navigator.show(area)
            actions.toasts.show("Moved") { undone += 1 }
            #expect(await screen.press(.us("z", [.command])))
            #expect(actions.toasts.toast == nil)
        }
        #expect(undone == Area.allCases.count)
        screen.navigator.show(.calendar)
        #expect(await !screen.press(.us("z", [.command])))
        #expect(undone == Area.allCases.count)
    }

    @Test func aTextKeepsItsOwnUndo() {
        actions.toasts.show("Moved") { Issue.record("Undone") }
        #expect(!actions.press(.us("z", [.command]), target: .text, at: 0))
        #expect(actions.toasts.toast?.canUndo == true)
    }

    @Test func aMessageDoesNotCloseTheOneAfterIt() throws {
        let toasts = ToastModel()
        toasts.show("First")
        let first = try #require(toasts.toast)
        toasts.show("Second")
        toasts.close(first)
        #expect(toasts.toast?.text == "Second")
        #expect(toasts.toast?.canUndo == false)
    }
}
