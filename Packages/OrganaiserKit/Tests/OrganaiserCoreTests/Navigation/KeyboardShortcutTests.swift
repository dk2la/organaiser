import OrganaiserCore
import Testing

struct KeyboardShortcutTests {
    @Test func commandAndANumberSwitchToTheAreasInSidebarOrder() {
        let shortcuts = Area.allCases.map { AppAction.showArea($0).shortcut.description }
        #expect(shortcuts == ["⌘1", "⌘2", "⌘3", "⌘4", "⌘5", "⌘6"])
    }

    @Test func newTaskNoteAndEventShareCommandN() {
        #expect(AppAction.newTask.shortcut.description == "⌘N")
        #expect(AppAction.newNote.shortcut.description == "⇧⌘N")
        #expect(AppAction.newEvent.shortcut.description == "⌥⌘N")
    }

    @Test func noTwoActionsShareAShortcut() {
        var seen: [KeyCombination: AppAction] = [:]
        for action in AppAction.allCases {
            if let other = seen[action.shortcut] {
                Issue.record("\(action.title) and \(other.title) both use \(action.shortcut)")
            }
            seen[action.shortcut] = action
        }
    }

    @Test func noActionTakesAStandardMacShortcut() {
        let standard: Set<String> = [
            "⌘Q", "⌘W", "⌘H", "⌥⌘H", "⌘M", "⌘,", "⌘Z", "⇧⌘Z", "⌘X", "⌘C", "⌘V", "⌘A",
            "⌘F", "⌘G", "⇧⌘G", "⌘P", "⌘O", "⌃⌘S", "⌃⌘F", "⌘`", "⌘?"
        ]
        for action in AppAction.allCases {
            #expect(!standard.contains(action.shortcut.description), "\(action.title) takes \(action.shortcut)")
        }
    }

    @Test func everyActionHasATitle() {
        for action in AppAction.allCases {
            #expect(!action.title.isEmpty)
        }
    }

    @Test func shortcutsReadTheWayMacMenusShowThem() {
        #expect(KeyCombination(.leftArrow).description == "⌘←")
        #expect(KeyCombination(.return).description == "⌘↩")
        #expect(KeyCombination("k", [.control, .option, .shift]).description == "⌃⌥⇧⌘K")
    }
}
