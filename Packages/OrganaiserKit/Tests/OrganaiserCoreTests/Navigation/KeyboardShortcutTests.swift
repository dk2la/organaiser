@testable import OrganaiserCore
import Testing

struct KeyboardShortcutTests {
    @Test func commandAndANumberSwitchToTheAreasInSidebarOrder() {
        let shortcuts = Area.allCases.compactMap { AppAction.showArea($0).readableKeys.first }
        #expect(shortcuts == ["⌘1", "⌘2", "⌘3", "⌘4", "⌘5", "⌘6"])
    }

    @Test func gAndALetterGoToNotesTheCalendarAndTheTracker() {
        #expect(AppAction.showArea(.notes).readableKeys.last == "G then N")
        #expect(AppAction.showArea(.calendar).readableKeys.last == "G then C")
        #expect(AppAction.showArea(.tracker).readableKeys.last == "G then T")
        #expect(AppAction.showArea(.trash).readableKeys == ["⌘6"])
    }

    /// The keys of the spec (issue #76, "Keyboard and palette") for the features that exist so far.
    @Test(arguments: [
        (AppAction.newTask, ["⌘N", "C"]),
        (.newNote, ["⇧⌘N", "C"]),
        (.newEvent, ["⌥⌘N", "C"]),
        (.quickEntry, ["Q"]),
        (.dictate, ["⇧Q"]),
        (.showToday, ["⌘T", "T"]),
        (.showPrevious, ["⌘←", "K"]),
        (.showNext, ["⌘→", "J"]),
        (.showWeek, ["W"]),
        (.showMonth, ["M"]),
        (.changeEventDate, ["D"]),
        (.deleteEvent, ["⌘⌫"]),
        (.commandPalette, ["⌘K"]),
        (.showShortcuts, ["?"]),
        (.changeStatus, ["S"]),
        (.setPriority, ["P"]),
        (.setLabels, ["L"]),
        (.setAgent, ["A"]),
        (.addSubtask, ["⇧⌘O"]),
        (.setParent, ["⇧⌘P"]),
        (.setBlockedBy, ["M then B"]),
        (.setBlocks, ["M then X"]),
        (.setRelated, ["M then R"]),
        (.setDuplicateOf, ["M then M"]),
        (.createTask, ["⌘↩"]),
        (.findTasks, ["⌘↩"]),
        (.setDeadline, ["⇧D"]),
        (.setPlannedDate, ["D"]),
        (.moveToProject, ["⇧⌘M"]),
        (.setEpic, ["⇧P"]),
        (.setSprint, ["⇧C"]),
        (.moveToTrash, ["⌘⌫"]),
        (.highlightPrevious, ["↑", "K"]),
        (.highlightNext, ["↓", "J"]),
        (.highlightPreviousColumn, ["←"]),
        (.highlightNextColumn, ["→"]),
        (.toggleSelection, ["X"]),
        (.extendSelection, ["⇧X"]),
        (.selectAll, ["⌘A"]),
        (.clearSelection, ["Esc"]),
        (.openTask, ["↩"]),
        (.peek, ["Space"]),
        (.moveUp, ["⌥↑"]),
        (.moveDown, ["⌥↓"]),
        (.moveToTop, ["⌥⇧↑"]),
        (.moveToBottom, ["⌥⇧↓"]),
        (.switchLayout, ["⌘B"]),
        (.addFilter, ["F"]),
        (.displayOptions, ["⇧V"]),
        (.search, ["/"]),
        (.saveView, ["⌥V"]),
        (.pinView, ["⌥F"]),
        (.goToToday, ["G then M"]),
        (.undo, ["⌘Z"]),
        (.copyBranchName, ["⇧⌘."])
    ])
    func actionsHaveTheKeysOfTheSpec(action: AppAction, keys: [String]) {
        #expect(action.readableKeys == keys)
    }

    @Test func noTwoActionsClashWhereBothApply() {
        let shortcuts = AppAction.allCases.flatMap { action in action.shortcuts.map { (action, $0) } }
        for (index, (action, shortcut)) in shortcuts.enumerated() {
            for (other, otherShortcut) in shortcuts[(index + 1)...] where shortcut.clashes(with: otherShortcut) {
                Issue.record("\(action.title) (\(shortcut.keys)) clashes with \(other.title) (\(otherShortcut.keys))")
            }
        }
    }

    @Test func shortcutsClashOnlyInTheSamePlaceAndAlsoWhenOneBeginsWithTheOther() {
        let relation = KeySequence(KeyCombination("m"), KeyCombination("b"))
        let inList = ActionShortcut(relation, in: [.list, .board])

        #expect(inList.clashes(with: ActionShortcut(relation, in: [.board])))
        #expect(!inList.clashes(with: ActionShortcut(relation, in: [.calendar])))
        #expect(inList.clashes(with: ActionShortcut(KeySequence(KeyCombination("m")), in: [.list])))
        #expect(ActionShortcut(KeySequence(KeyCombination("m")), in: [.list]).clashes(with: inList))
        #expect(!inList.clashes(with: ActionShortcut(KeySequence(KeyCombination("b")), in: [.list])))
        #expect(!inList.clashes(with: ActionShortcut(KeySequence(KeyCombination("m", [.command])), in: [.list])))
    }

    @Test func noActionTakesAStandardMacShortcutForSomethingElse() {
        let standard: Set<String> = [
            "⌘Q", "⌘W", "⌥⌘W", "⌘H", "⌥⌘H", "⌘M", "⌥⌘M", "⌘,", "⌘Z", "⇧⌘Z", "⌘X", "⌘C", "⌘V", "⌘A",
            "⌘F", "⌘G", "⇧⌘G", "⌘P", "⌘O", "⌃⌘S", "⌃⌘F", "⌘`", "⌘?", "⌃⌘Q", "⇧⌘Q", "⌘Space", "⌃⌘Space",
            "⇧⌘3", "⇧⌘4", "⇧⌘5", "⌥⌘Esc"
        ]
        // These do what the Mac means by them.
        let sameMeaning: [AppAction: String] = [.undo: "⌘Z", .selectAll: "⌘A", .showSettings: "⌘,"]
        for action in AppAction.allCases {
            for keys in action.readableKeys where standard.contains(keys) {
                #expect(sameMeaning[action] == keys, "\(action.title) takes \(keys)")
            }
        }
    }

    @Test func everyActionHasAUniqueTitleAndItsShortcutsApplySomewhere() {
        for action in AppAction.allCases {
            #expect(!action.title.isEmpty)
            // The others are in the palette and the right-click menu.
            #expect(!action.shortcuts.isEmpty || action.group == .savedView
                || [.emptyTrash, .newProject, .showTranscript, .cleanUpText].contains(action))
            #expect(action.shortcuts.allSatisfy { !$0.places.isEmpty })
        }
        #expect(Set(AppAction.allCases.map(\.title)).count == AppAction.allCases.count)
    }

    @Test func aMenuShowsOnlyKeysWithCommandSoItNeverTakesATypedLetter() {
        #expect(AppAction.newTask.menuKeys?.description == "⌘N")
        #expect(AppAction.moveToTrash.menuKeys?.description == "⌘⌫")
        #expect(AppAction.changeStatus.menuKeys == nil)
        #expect(AppAction.moveUp.menuKeys == nil)
        #expect(AppAction.goToToday.menuKeys == nil)
    }

    @Test func aTooltipNamesTheActionAndItsMainKeys() {
        #expect(AppAction.newTask.tooltip == "New Task (⌘N)")
        #expect(AppAction.changeStatus.tooltip == "Change Status (S)")
    }

    @Test func everyActionIsInOneGroup() {
        let listed = ActionGroup.allCases.flatMap(\.actions)
        #expect(listed.count == AppAction.allCases.count)
        #expect(Set(listed) == Set(AppAction.allCases))
        #expect(ActionGroup.allCases.allSatisfy { !$0.actions.isEmpty })
        #expect(ActionGroup.savedView.actionsWithKeys == [.saveView, .pinView])
        #expect(ActionGroup.create.actions
            == [.newNote, .newEvent, .newTask, .newProject, .quickEntry, .dictate])
    }

    @Test @MainActor func theShortcutListBeginsWithTheKeysUsedMostAndHasAllOthersBelow() {
        let main = ShortcutList.sections[0].rows.map { "\($0.title): \($0.keys.joined(separator: ", "))" }
        #expect(main == [
            "Commands: ⌘K", "Create here: C", "Quick entry: Q", "Dictate: ⇧Q", "Next, previous: J K",
            "Write in the note: ↩", "Leave the text: Esc", "Select: X", "Move to Project: ⇧⌘M", "Find Tasks: ⌘↩",
            "Move to Trash: ⌘⌫", "Undo: ⌘Z", "Go to Notes, Calendar, Tracker: G then N C T", "This list: ?"
        ])
        #expect(ShortcutList.sections.last?.rows.map(\.keys) == [["/"], ["⌘B"], ["⌘I"], ["⇧⌘K"], ["⇧⌘U"]])
        let others = ShortcutList.sections.dropFirst().flatMap(\.rows)
        #expect(Set(others.map(\.title)).count == others.count)
        for action in AppAction.allCases where !action.shortcuts.isEmpty && !ShortcutList.mainActions.contains(action) {
            #expect(others.contains { $0.title == action.name }, "\(action.name) is missing")
        }
    }

    @Test func shortcutsReadTheWayMacMenusShowThem() {
        #expect(KeyCombination(.leftArrow, [.command]).description == "⌘←")
        #expect(KeyCombination(.return, [.command]).description == "⌘↩")
        #expect(KeyCombination("k", [.control, .option, .shift, .command]).description == "⌃⌥⇧⌘K")
        #expect(KeySequence(KeyCombination("m"), KeyCombination("b")).description == "M then B")
    }
}
