/// A key plus modifiers, as a Mac menu shows it (e.g. ⌥⌘N). UI-free: the apps turn it into
/// a SwiftUI `KeyboardShortcut`.
public struct KeyCombination: Hashable, Sendable, CustomStringConvertible {
    public enum Key: Hashable, Sendable {
        /// A letter (in lower case), a digit or a sign. A sign is written as it is typed: `?`, not ⇧/.
        case character(Character)
        case leftArrow
        case rightArrow
        case upArrow
        case downArrow
        case `return`
        case space
        case escape
        /// Backspace (⌫).
        case delete
    }

    public enum Modifier: Hashable, Sendable, CaseIterable {
        case control
        case option
        case shift
        case command
    }

    public let key: Key
    public let modifiers: Set<Modifier>

    public init(_ key: Key, _ modifiers: Set<Modifier> = []) {
        self.key = key
        self.modifiers = modifiers
    }

    /// Mac order: ⌃⌥⇧⌘ then the key.
    public var description: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        switch key {
        case .character(let character): text += character.uppercased()
        case .leftArrow: text += "←"
        case .rightArrow: text += "→"
        case .upArrow: text += "↑"
        case .downArrow: text += "↓"
        case .return: text += "↩"
        case .space: text += "Space"
        case .escape: text += "Esc"
        case .delete: text += "⌫"
        }
        return text
    }
}

/// Lets a shortcut be written as `KeyCombination("n", [.command])`.
extension KeyCombination.Key: ExpressibleByExtendedGraphemeClusterLiteral {
    public init(extendedGraphemeClusterLiteral value: Character) {
        self = .character(Character(value.lowercased()))
    }
}

/// The keys of a shortcut: one combination, or two pressed one after the other (`G then M`).
public struct KeySequence: Hashable, Sendable, CustomStringConvertible {
    public let first: KeyCombination
    public let second: KeyCombination?

    public init(_ first: KeyCombination, _ second: KeyCombination? = nil) {
        self.first = first
        self.second = second
    }

    public var description: String {
        guard let second else { return first.description }
        return "\(first) then \(second)"
    }
}

/// Where the user is when a key is pressed.
public enum ShortcutPlace: Hashable, Sendable, CaseIterable {
    /// The Tracker's list of Tasks.
    case list
    /// The Tracker's board.
    case board
    /// A Task opened from the list or board.
    case openTask
    /// The other pages of the Tracker, such as an epic, the settings of a Project or the drafts.
    case trackerPage
    /// A dialog, such as the one for a new Task.
    case dialog
    case calendar
    case notes
    case capture
    /// The other screens: Activity log and Trash.
    case elsewhere
}

/// One way to run an `AppAction` from the keyboard, and where it applies.
public struct ActionShortcut: Hashable, Sendable {
    public let keys: KeySequence
    public let places: Set<ShortcutPlace>

    public init(_ keys: KeySequence, in places: Set<ShortcutPlace>) {
        self.keys = keys
        self.places = places
    }

    /// Whether the two cannot both work: in some place they share, their keys are the same, or one is
    /// the first key of the other.
    public func clashes(with other: ActionShortcut) -> Bool {
        guard keys.first == other.keys.first, !places.isDisjoint(with: other.places) else { return false }
        return keys.second == nil || other.keys.second == nil || keys.second == other.keys.second
    }
}
