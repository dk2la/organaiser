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
        navigator.perform(.newTask)
        #expect(navigator.selectedArea == .tracker)
        #expect(navigator.request == .newTask)
        #expect(navigator.take(.newTask))
        #expect(navigator.request == nil)
        #expect(!navigator.take(.newTask))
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
}
