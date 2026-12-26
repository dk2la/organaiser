import OrganaiserCore
import Testing

struct ShortcutMatcherTests {
    // MARK: One key

    @Test func aSingleKeyRunsItsActionInTheListTheBoardAndAnOpenTask() {
        for place in [ShortcutPlace.list, .board, .openTask] {
            var matcher = ShortcutMatcher()
            #expect(matcher.press(.us("s"), in: place, at: 0) == .action(.changeStatus))
        }
    }

    @Test func modifiersAreExact() {
        var matcher = ShortcutMatcher()
        #expect(matcher.press(.us("d"), in: .list, at: 0) == .action(.setPlannedDate))
        #expect(matcher.press(.us("d", [.shift]), in: .list, at: 1) == .action(.setDeadline))
        #expect(matcher.press(.us("d", [.control]), in: .list, at: 2) == .none)
        #expect(matcher.press(.us("m", [.shift, .command]), in: .list, at: 3) == .action(.moveToProject))
    }

    @Test func aShortcutDoesNothingWhereItDoesNotApply() {
        var matcher = ShortcutMatcher()
        #expect(matcher.press(.us("s"), in: .calendar, at: 0) == .none)
        #expect(matcher.press(.us("x"), in: .openTask, at: 1) == .none)
        #expect(matcher.press(.us(.rightArrow), in: .list, at: 2) == .none)
        #expect(matcher.press(.us(.rightArrow), in: .board, at: 3) == .action(.highlightNextColumn))
    }

    @Test func aShortcutThatAppliesAnywhereWorksInEveryPlace() {
        for place in ShortcutPlace.allCases {
            var matcher = ShortcutMatcher()
            #expect(matcher.press(.us("n", [.command]), in: place, at: 0) == .action(.newTask))
        }
    }

    @Test func keysThatAreNotCharactersMatch() {
        let expected: [(PressedKey, AppAction)] = [
            (.us(.upArrow), .highlightPrevious), (.us(.downArrow), .highlightNext),
            (.us(.downArrow, [.option, .shift]), .moveToBottom), (.us(.space), .peek), (.us(.return), .openTask),
            (.us(.escape), .clearSelection), (.us(.delete, [.command]), .moveToTrash)
        ]
        for (key, action) in expected {
            var matcher = ShortcutMatcher()
            #expect(matcher.press(key, in: .list, at: 0) == .action(action))
        }
    }

    @Test func nothingHappensWhileTextIsBeingEdited() {
        var matcher = ShortcutMatcher()
        for key in [PressedKey.us("s"), .us("g"), .us(.space), .us("z", [.command]), .us("a", [.command])] {
            #expect(matcher.press(key, in: .openTask, isEditingText: true, at: 0) == .none)
        }
        // The G typed into the text did not start a sequence.
        #expect(matcher.press(.us("m"), in: .openTask, at: 0.1) == .waitingForNextKey)
    }

    // MARK: Two keys. A forgotten G shows in M starting a shortcut of its own (`M then B`) instead of ending one.

    @Test func twoKeysOneAfterTheOtherRunTheirAction() {
        var matcher = ShortcutMatcher()
        #expect(matcher.press(.us("g"), in: .list, at: 10) == .waitingForNextKey)
        #expect(matcher.press(.us("m"), in: .list, at: 10.5) == .action(.goToToday))
        #expect(matcher.press(.us("m"), in: .list, at: 10.6) == .waitingForNextKey)
    }

    @Test func aSequenceRunsOutAfterItsTimeLimit() {
        var matcher = ShortcutMatcher(timeLimit: 1)
        _ = matcher.press(.us("g"), in: .list, at: 10)
        #expect(matcher.press(.us("m"), in: .list, at: 11.1) == .waitingForNextKey)

        _ = matcher.press(.us("g"), in: .list, at: 20)
        #expect(matcher.press(.us("s"), in: .list, at: 21.1) == .action(.changeStatus))
    }

    @Test func aWrongSecondKeyEndsTheSequenceAndRunsNothingElse() {
        var matcher = ShortcutMatcher()
        _ = matcher.press(.us("g"), in: .list, at: 0)
        #expect(matcher.press(.us("s"), in: .list, at: 0.2) == .cancelled)
        #expect(matcher.press(.us("m"), in: .list, at: 0.4) == .waitingForNextKey)
    }

    @Test func editingTextOrGoingElsewhereEndsTheSequence() {
        var matcher = ShortcutMatcher()
        _ = matcher.press(.us("g"), in: .list, at: 0)
        _ = matcher.press(.us("a"), in: .list, isEditingText: true, at: 0.1)
        #expect(matcher.press(.us("m"), in: .list, at: 0.2) == .waitingForNextKey)

        _ = matcher.press(.us("g"), in: .list, at: 1)
        #expect(matcher.press(.us("s"), in: .openTask, at: 1.2) == .action(.changeStatus))
    }

    // MARK: Keyboard layouts

    @Test func shortcutsWorkWithARussianLayout() {
        // The key of S types "ы", the key of D types "в", and so on.
        let expected: [(PressedKey, AppAction)] = [
            (.russian("s", "ы"), .changeStatus), (.russian("d", "в", [.shift]), .setDeadline),
            (.russian("j", "о"), .highlightNext), (.russian("c", "с"), .newTask),
            (.russian("m", "ь", [.shift, .command]), .moveToProject), (.russian("z", "я", [.command]), .undo)
        ]
        for (key, action) in expected {
            var matcher = ShortcutMatcher()
            #expect(matcher.press(key, in: .list, at: 0) == .action(action))
        }
        var matcher = ShortcutMatcher()
        _ = matcher.press(.russian("g", "п"), in: .list, at: 0)
        #expect(matcher.press(.russian("m", "ь"), in: .list, at: 0.3) == .action(.goToToday))
    }

    @Test func aSignThatRussianLayoutsPutElsewhereWorksOnBothKeys() {
        var matcher = ShortcutMatcher()
        // On the "Russian – PC" layout the slash key types a full stop, and ⇧\ types the slash.
        #expect(matcher.press(.russian("/", "."), in: .list, at: 0) == .action(.search))
        let shifted = PressedKey(
            keyCode: 42, character: "\\", typed: "/", modifiers: [.shift], isLatinLayout: false)
        #expect(matcher.press(shifted, in: .list, at: 1) == .action(.search))
    }

    @Test func aLatinLayoutGoesByTheLetterNotByItsPlace() {
        var matcher = ShortcutMatcher()
        // On a French keyboard the key where a US one has Q types "a", and the key of US "A" types "q".
        let frenchA = PressedKey(keyCode: 12, character: "a", modifiers: [.command])
        #expect(matcher.press(frenchA, in: .list, at: 0) == .action(.selectAll))
        let frenchQ = PressedKey(keyCode: 0, character: "q", modifiers: [.command])
        #expect(matcher.press(frenchQ, in: .list, at: 1) == .none)
        // Dvorak types "s" with the key of US ";".
        #expect(matcher.press(PressedKey(keyCode: 41, character: "s"), in: .list, at: 2) == .action(.changeStatus))
    }

    @Test func aSignTypedWithShiftMatchesAsThatSign() {
        var matcher = ShortcutMatcher()
        // German: ⇧7 types the slash.
        let slash = PressedKey(keyCode: 26, character: "7", typed: "/", modifiers: [.shift])
        #expect(matcher.press(slash, in: .list, at: 0) == .action(.search))
    }

    @Test func capsLockDoesNotMatter() {
        var matcher = ShortcutMatcher()
        #expect(matcher.press(PressedKey(keyCode: 1, character: "S", typed: "S"), in: .list, at: 0)
            == .action(.changeStatus))
    }
}

/// A key of a US keyboard: its Mac virtual key code and what it types.
struct USKey: ExpressibleByExtendedGraphemeClusterLiteral {
    private static let codes: [Character: UInt16] = [
        "a": 0, "s": 1, "d": 2, "g": 5, "z": 6, "x": 7, "c": 8, "b": 11, "q": 12, "r": 15, "t": 17,
        "o": 31, "u": 32, "p": 35, "j": 38, "k": 40, "n": 45, "m": 46, "/": 44
    ]

    static let `return` = USKey(code: 36, character: "\r")
    static let space = USKey(code: 49, character: " ")
    static let delete = USKey(code: 51, character: "\u{7F}")
    static let escape = USKey(code: 53, character: "\u{1B}")
    static let leftArrow = USKey(code: 123, character: "\u{F702}")
    static let rightArrow = USKey(code: 124, character: "\u{F703}")
    static let downArrow = USKey(code: 125, character: "\u{F701}")
    static let upArrow = USKey(code: 126, character: "\u{F700}")

    let code: UInt16
    let character: Character
}

extension USKey {
    init(extendedGraphemeClusterLiteral value: Character) {
        // An unknown key gets a code no key has, so its test fails.
        self.init(code: Self.codes[value] ?? .max, character: value)
    }
}

extension PressedKey {
    static func us(_ key: USKey, _ modifiers: Set<KeyCombination.Modifier> = []) -> PressedKey {
        PressedKey(keyCode: key.code, character: key.character, modifiers: modifiers)
    }

    /// The same key while a Russian layout is active, where it types `character`.
    static func russian(
        _ key: USKey, _ character: Character, _ modifiers: Set<KeyCombination.Modifier> = []
    ) -> PressedKey {
        PressedKey(keyCode: key.code, character: character, modifiers: modifiers, isLatinLayout: false)
    }
}
