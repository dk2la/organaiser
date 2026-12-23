import OrganaiserCore
import Testing

/// The hotkeys that work in every app, over a system in memory: nothing is registered with macOS.
@MainActor
struct HotkeysModelTests {
    private let system = InMemoryHotkeySystem()
    private let pressed = PressedHotkeys()
    private let other = HotkeyKeys(keyCode: 40, modifiers: [.control, .option])

    @MainActor
    private final class PressedHotkeys { var all: [GlobalHotkey] = [] }

    private func start() -> HotkeysModel {
        let model = HotkeysModel(system: system)
        model.start { [pressed] in pressed.all.append($0) }
        return model
    }

    private func press(_ keys: HotkeyKeys?) -> [GlobalHotkey] {
        pressed.all = []
        if let keys { system.press(keys) }
        return pressed.all
    }

    @Test func eachHotkeyWorksWithItsDefault() {
        let model = start()
        #expect(model.keys(for: .capture) == HotkeyKeys(keyCode: 49, modifiers: [.option, .shift]))
        #expect(model.keys(for: .newTask) == HotkeyKeys(keyCode: 45, modifiers: [.control, .option, .command]))
        #expect(press(model.keys(for: .capture)) == [.capture])
        #expect(press(model.keys(for: .newTask)) == [.newTask])
        #expect(GlobalHotkey.allCases.allSatisfy { model.problem(with: $0) == nil })
    }

    @Test func nothingIsRegisteredBeforeTheStart() {
        let model = HotkeysModel(system: system)
        #expect(model.keys(for: .capture) != nil)
        #expect(system.listening.isEmpty)
    }

    @Test func aChangedHotkeyReplacesTheOldOneAndIsKept() {
        let model = start()
        let old = model.keys(for: .newTask)
        model.set(other, for: .newTask)
        #expect(press(old).isEmpty)
        #expect(press(other) == [.newTask])
        #expect(start().keys(for: .newTask) == other)
    }

    @Test func aRemovedHotkeyStaysRemoved() {
        let old = start().keys(for: .newTask)
        start().set(nil, for: .newTask)
        let model = start()
        #expect(model.keys(for: .newTask) == nil)
        #expect(model.problem(with: .newTask) == nil)
        #expect(press(old).isEmpty)
    }

    @Test func theTwoCannotBeTheSame() throws {
        let model = start()
        let capture = try #require(model.keys(for: .capture))
        let newTask = model.keys(for: .newTask)
        #expect(model.whyNot(capture, for: .newTask) == "This is already the hotkey for Capture.")
        #expect(model.whyNot(capture, for: .capture) == nil)
        #expect(model.whyNot(other, for: .newTask) == nil)

        model.set(capture, for: .newTask)
        #expect(model.keys(for: .newTask) == newTask)
        #expect(press(capture) == [.capture])
        #expect(press(newTask) == [.newTask])
    }

    /// Someone may have chosen for Capture what is now the default for a new Task.
    @Test func captureKeepsItsHotkeyWhenTheDefaultOfANewTaskIsTheSame() {
        let same = GlobalHotkey.newTask.defaultKeys
        system.keep(same, for: .capture)
        let model = start()
        #expect(press(same) == [.capture])
        #expect(model.problem(with: .capture) == nil)
        #expect(model.problem(with: .newTask) == .sameAs(.capture))

        model.set(other, for: .capture)
        #expect(model.problem(with: .newTask) == nil)
        #expect(press(same) == [.newTask])
    }

    @Test func aHotkeyOfAnotherAppIsReported() {
        system.takenByOtherApps = [other]
        let model = start()
        model.set(other, for: .newTask)
        #expect(model.keys(for: .newTask) == other)
        #expect(model.problem(with: .newTask) == .usedElsewhere)
        #expect(model.problem(with: .capture) == nil)

        system.takenByOtherApps = []
        model.checkAgain()
        #expect(model.problem(with: .newTask) == nil)
        #expect(press(other) == [.newTask])
    }
}
