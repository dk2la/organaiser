import Foundation
@testable import OrganaiserCore
import Testing

/// Which pressed keys the window's Tasks take, and which go on to text, menus and other windows.
@MainActor
struct TaskActionsKeyTests {
    private let screen = TaskActionsTestbed()
    private var actions: TaskActionsModel { screen.actions }

    private func oneTask() async throws {
        try await screen.bed.task("One")
        try await screen.bed.task("Two")
        await screen.open(.allTasks)
        await screen.press(.us(.downArrow))
    }

    @Test(arguments: [TaskActionsModel.KeyTarget.text, .elsewhere])
    func keysForTextOrAnotherWindowAreLeftAlone(_ target: TaskActionsModel.KeyTarget) async throws {
        try await oneTask()
        let keys: [PressedKey] = [
            .us("s"), .us("x"), .us(.space), .us(.return), .us("z", [.command]), .us("a", [.command]),
            .us(.delete, [.command]), .us(.escape)
        ]
        for key in keys { #expect(!actions.press(key, target: target, at: 0)) }
        await actions.settle()
        #expect(actions.menu == nil)
        #expect(screen.selected.isEmpty)
        #expect(screen.tracker.groups.flatMap(\.tasks).count == 2)
    }

    @Test func cStartsANoteInNotesButIsTypedInItsText() async {
        screen.navigator.show(.notes)
        #expect(!actions.press(.us("c"), target: .text, at: 0))
        #expect(screen.navigator.request == nil)

        #expect(await screen.press(.us("c")))
        #expect(screen.navigator.request == .newNote)
    }

    @Test func inAnotherAreaTheTasksAreOutOfReach() async throws {
        try await oneTask()
        for area in Area.allCases where area != .tracker {
            screen.navigator.show(area)
            for key in [PressedKey.us("s"), .us("x"), .us(.delete, [.command])] {
                #expect(await !screen.press(key))
            }
            // In Notes it is for the changes of Notes.
            #expect(await screen.press(.us("z", [.command])) == (area == .notes))
            #expect(screen.tracker.groups.flatMap(\.tasks).count == 2)
        }
        screen.navigator.showStart(of: .tracker)
        screen.navigator.open(.drafts)
        for key in [PressedKey.us("s"), .us("x"), .us(.delete, [.command]), .us(.escape)] {
            #expect(await !screen.press(key))
        }
    }

    @Test(arguments: [AppRoute.epics(UUID()), .epic(UUID()), .projectSettings(UUID()), .drafts])
    func everyPageOfTheTrackerHasTheKeysThatAreAboutNoTask(_ page: AppRoute) async throws {
        try await oneTask()
        screen.navigator.showStart(of: .tracker)
        screen.navigator.open(page)
        #expect(await screen.press(.us("z", [.command])))
        #expect(screen.tracker.groups.flatMap(\.tasks).map(\.title) == ["One"])
        #expect(await screen.press(.us("c")))
        #expect(actions.newTask != nil)
        actions.newTask = nil
        #expect(await screen.press(.us("/")))
        #expect(screen.navigator.take(.searchTasks))
        #expect(screen.navigator.path.isEmpty)
    }

    @Test func theLayoutChangesOnlyWhereItIsSeen() async throws {
        try await oneTask()
        let task = try #require(screen.tracker.groups.first?.tasks.first)
        for route in [AppRoute.task(task.id), .epic(UUID())] {
            screen.navigator.open(route)
            #expect(!actions.perform(.switchLayout))
            #expect(!actions.isInOverview)
            screen.navigator.goBack()
        }
        await screen.press(.us("c"))
        #expect(!actions.perform(.switchLayout))
        actions.newTask = nil
        #expect(screen.tracker.place.layout == .list)
        #expect(actions.perform(.switchLayout))
        #expect(screen.tracker.place.layout == .board)
    }

    @Test func aFocusedButtonKeepsTheKeysThatPressIt() async throws {
        try await oneTask()
        for key in [PressedKey.us(.space), .us(.return), .us(.downArrow), .us(.upArrow)] {
            #expect(!actions.press(key, target: .control, at: 0))
        }
        #expect(screen.highlighted == "One")
        #expect(actions.peekedTask == nil && screen.navigator.path.isEmpty)
        #expect(actions.press(.us("x"), target: .control, at: 1))
        #expect(screen.selected == ["One"])
    }

    @Test func theMenuBarKeepsItsKeys() async throws {
        try await oneTask()
        #expect(await !screen.press(.us("n", [.command])))
        #expect(await !screen.press(PressedKey(keyCode: 11, character: "b", modifiers: [.command])))
        #expect(await screen.press(.us("a", [.command])))
    }

    @Test func aHeldKeyMovesOnButDoesNothingElseTwice() async throws {
        try await oneTask()
        #expect(actions.press(.us(.downArrow), isRepeat: true, at: 1))
        #expect(screen.highlighted == "Two")
        // Taken, so that the Mac does not beep, but without effect.
        #expect(actions.press(.us("x"), isRepeat: true, at: 1))
        #expect(actions.press(.us(.space), isRepeat: true, at: 1))
        #expect(screen.selected.isEmpty)
        #expect(actions.peekedTask == nil)
    }

    @Test func holdingTheFirstKeyOfTwoDoesNotEndThem() async throws {
        try await oneTask()
        #expect(actions.press(.us("g"), at: 0))
        #expect(actions.press(.us("g"), isRepeat: true, at: 0.4))
        #expect(actions.press(.us("m"), at: 0.6))
        #expect(screen.tracker.view == .today)
    }

    @Test func aRussianLayoutUsesTheSameKeys() async throws {
        try await oneTask()
        await screen.press(.russian("x", "ч"), .russian("s", "ы"))
        #expect(screen.selected == ["One"])
        #expect(actions.menu?.content.prompt == AppAction.changeStatus.title)
    }

    @Test func keysTypedBeforeAMenuTakesTheKeyboardDoNotReachTheTasks() async throws {
        try await oneTask()
        #expect(actions.press(.us("p"), at: 0))
        #expect(actions.press(.us("x"), at: 0.01))  // Still opening.
        await actions.settle()
        #expect(actions.menu != nil)
        #expect(actions.press(.us("x"), at: 0.1))
        #expect(!actions.press(PressedKey(keyCode: 12, character: "q", modifiers: [.command]), at: 0.2))
        #expect(screen.selected.isEmpty)
        #expect(actions.press(.us(.escape), at: 0.3))
        #expect(actions.menu == nil)
    }

    @Test func escapeStopsAMenuThatIsStillOpening() async throws {
        try await oneTask()
        await screen.press(.us("x"))
        await screen.press(.us("p"), .us(.escape))
        #expect(actions.menu == nil)
        #expect(screen.selected == ["One"])
        #expect(await screen.press(.us("x")))
        #expect(screen.selected.isEmpty)
    }
}
