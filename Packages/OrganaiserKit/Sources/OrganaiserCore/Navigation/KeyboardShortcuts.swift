/// A key plus modifiers, as a Mac menu shows it (e.g. ⌥⌘N). UI-free: the apps turn it into
/// a SwiftUI `KeyboardShortcut`. Every shortcut includes Command.
public struct KeyCombination: Hashable, Sendable, CustomStringConvertible {
    public enum Key: Hashable, Sendable {
        case character(Character)
        case leftArrow
        case rightArrow
        case `return`
    }

    /// Modifiers besides Command, which is always held.
    public enum Modifier: Hashable, Sendable, CaseIterable {
        case control
        case option
        case shift
    }

    public let key: Key
    public let modifiers: Set<Modifier>

    public init(_ key: Key, _ modifiers: Set<Modifier> = []) {
        self.key = key
        self.modifiers = modifiers
    }

    public init(_ character: Character, _ modifiers: Set<Modifier> = []) {
        self.init(.character(Character(character.lowercased())), modifiers)
    }

    /// Mac order: ⌃⌥⇧⌘ then the key.
    public var description: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        text += "⌘"
        switch key {
        case .character(let character): text += character.uppercased()
        case .leftArrow: text += "←"
        case .rightArrow: text += "→"
        case .return: text += "↩"
        }
        return text
    }
}

/// Everything the user can do from the Mac keyboard, with its one shortcut. This is the single
/// list of the app's shortcuts: a test checks that no two clash and none takes a standard Mac one.
public enum AppAction: Hashable, Sendable {
    /// Switch to an Area (View menu).
    case showArea(Area)
    /// Create an item (File menu); opens the item's Area.
    case newTask
    case newNote
    case newEvent
    /// Open a Task by its Task key (Go menu); opens the Tracker.
    case goToTaskKey
    /// Calendar navigation (Go menu), while the Calendar is shown.
    case showToday
    case showPrevious
    case showNext
    /// Screen buttons: a Note's Edit and Save.
    case editNote
    case saveNote
    /// Capture screen buttons.
    case makeProposals
    case toggleRecording

    public static var allCases: [AppAction] {
        Area.allCases.map(AppAction.showArea) + [
            .newTask, .newNote, .newEvent, .goToTaskKey,
            .showToday, .showPrevious, .showNext,
            .editNote, .saveNote, .makeProposals, .toggleRecording,
        ]
    }

    public var shortcut: KeyCombination {
        switch self {
        case .showArea(let area):
            let number = (Area.allCases.firstIndex(of: area) ?? 0) + 1
            return KeyCombination(Character(String(number)))
        case .newTask: return KeyCombination("n")
        case .newNote: return KeyCombination("n", [.shift])
        case .newEvent: return KeyCombination("n", [.option])
        case .goToTaskKey: return KeyCombination("k")
        case .showToday: return KeyCombination("t")
        case .showPrevious: return KeyCombination(.leftArrow)
        case .showNext: return KeyCombination(.rightArrow)
        case .editNote: return KeyCombination("e")
        case .saveNote: return KeyCombination("s")
        case .makeProposals: return KeyCombination(.return)
        case .toggleRecording: return KeyCombination("r")
        }
    }

    /// The menu item or button title.
    public var title: String {
        switch self {
        case .showArea(let area): area.title
        case .newTask: "New Task"
        case .newNote: "New Note"
        case .newEvent: "New Event"
        case .goToTaskKey: "Go to Task Key…"
        case .showToday: "Today"
        case .showPrevious: "Previous"
        case .showNext: "Next"
        case .editNote: "Edit"
        case .saveNote: "Save"
        case .makeProposals: "Make Proposals"
        case .toggleRecording: "Record"
        }
    }
}
