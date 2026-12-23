import Foundation
import OrganaiserCore
import Testing

@MainActor
struct AppNavigatorTests {
    @Test func showingAnAreaSelectsIt() {
        let navigator = AppNavigator()
        navigator.show(.notes)
        #expect(navigator.selectedArea == .notes)
    }

    @Test func aNewItemRequestOpensItsAreaAndWaitsForThatAreaToTakeIt() {
        let navigator = AppNavigator(selectedArea: .calendar)
        navigator.perform(.goToTaskKey)
        #expect(navigator.selectedArea == .tracker)
        #expect(navigator.request == .goToTaskKey)
        #expect(navigator.take(.goToTaskKey))
        #expect(navigator.request == nil)
        #expect(!navigator.take(.goToTaskKey))
    }

    @Test func eachRequestOpensTheRightArea() {
        let navigator = AppNavigator()
        navigator.perform(.newNote)
        #expect(navigator.selectedArea == .notes)
        navigator.perform(.newEvent)
        #expect(navigator.selectedArea == .calendar)
        navigator.perform(.goToTaskKey)
        #expect(navigator.selectedArea == .tracker)
    }

    @Test func anAreaCannotTakeAnotherAreasRequest() {
        let navigator = AppNavigator()
        navigator.perform(.newNote)
        #expect(!navigator.take(.newEvent))
        #expect(navigator.request == .newNote)
    }

    @Test func theLatestRequestWins() {
        let navigator = AppNavigator()
        navigator.perform(.newNote)
        navigator.perform(.newEvent)
        #expect(navigator.request == .newEvent)
    }

    // MARK: Screens over an Area

    @Test func aTaskOpensOverTheAreaTheUserIsInAndGoingBackReturnsThere() {
        let navigator = AppNavigator(selectedArea: .notes)
        let task = UUID()
        navigator.open(task: task)
        #expect(navigator.selectedArea == .notes)
        #expect(navigator.openTask == task)
        navigator.goBack()
        #expect(navigator.openTask == nil)
        #expect(navigator.path.isEmpty)
        navigator.goBack()  // Nothing left to leave.
        #expect(navigator.selectedArea == .notes)
    }

    @Test func eachAreaKeepsItsScreensUntilItIsOpenedAnew() {
        let navigator = AppNavigator(selectedArea: .tracker)
        let task = UUID()
        navigator.open(task: task)
        navigator.show(.calendar)
        #expect(navigator.openTask == nil)
        navigator.show(.tracker)
        #expect(navigator.openTask == task)
        navigator.showStart(of: .tracker)
        #expect(navigator.openTask == nil)
    }

    @Test func goingRoundBetweenATaskAndItsNoteDoesNotPileUpScreens() {
        let navigator = AppNavigator(selectedArea: .tracker)
        let (task, note) = (UUID(), UUID())
        navigator.open(task: task)
        navigator.open(note: note)
        #expect(navigator.path == [.task(task), .note(note)])
        #expect(navigator.openTask == nil)
        navigator.open(task: task)
        #expect(navigator.path == [.task(task)])
    }

    @Test func aRequestStartsFromTheAreasOwnScreen() {
        let navigator = AppNavigator(selectedArea: .tracker)
        navigator.open(task: UUID())
        navigator.perform(.goToTaskKey)
        #expect(navigator.path.isEmpty)
    }

    @Test func aDeletedTaskIsClosedWhereverItIsOpen() {
        let navigator = AppNavigator(selectedArea: .notes)
        let (task, note) = (UUID(), UUID())
        navigator.open(task: task)
        navigator.open(note: note)
        navigator.close(task: task)
        #expect(navigator.path == [.note(note)])
    }
}
