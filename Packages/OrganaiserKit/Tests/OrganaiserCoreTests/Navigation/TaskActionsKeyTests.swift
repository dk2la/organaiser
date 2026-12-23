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

    @Test func inAnotherAreaTheTasksAreOutOfReach() async throws {
        try await oneTask()
        for area in Area.allCases where area != .tracker {
            screen.navigator.show(area)
            for key in [PressedKey.us("s"), .us("x"), .us(.delete, [.command]), .us("z", [.command])] {
                #expect(await !screen.press(key))
            }
        }
        screen.navigator.showStart(of: .tracker)
        screen.navigator.open(.projects)
        #expect(await !screen.press(.us("s")))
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
