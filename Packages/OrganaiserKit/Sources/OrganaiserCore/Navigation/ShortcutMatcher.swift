/// Turns pressed keys into actions, from the app's one list of shortcuts (`AppAction`). It remembers the first
/// key of a two-key shortcut such as `G then M` until the second one comes or its time runs out.
///
/// It gives nothing while text is being edited, also for keys with Command: there `⌘A` and `⌘Z` belong to
/// the text. Shortcuts that should work while typing, such as `⌘N`, reach the app through its menus.
public struct ShortcutMatcher: Sendable {
    /// What a pressed key means.
    public enum Match: Hashable, Sendable {
        /// Not a shortcut here: the key goes on to whoever wants it.
        case none
        /// The first key of a two-key shortcut.
        case waitingForNextKey
        /// The wrong second key: it ends the two-key shortcut and does nothing, so that a slip after
        /// `G` does not change a Task.
        case cancelled
        case action(AppAction)
    }

    private struct Pending: Sendable {
        let keys: [KeyCombination]
        let place: ShortcutPlace
        let time: Double
    }

    /// How long after the first key the second one still counts, in seconds.
    private let timeLimit: Double
    private var pending: Pending?

    public init(timeLimit: Double = 1) {
        self.timeLimit = timeLimit
    }

    /// - Parameter time: when the key was pressed, in seconds of any steady clock (`NSEvent.timestamp`).
    public mutating func press(
        _ key: PressedKey, in place: ShortcutPlace, isEditingText: Bool = false, at time: Double
    ) -> Match {
        let started = pending
        pending = nil
        guard !isEditingText else { return .none }
        let keys = key.combinations
        if let started, started.place == place, time - started.time <= timeLimit {
            let sequences = started.keys.flatMap { first in keys.map { KeySequence(first, $0) } }
            return Self.action(for: sequences, in: place).map(Match.action) ?? .cancelled
        }
        if let action = Self.action(for: keys.map { KeySequence($0) }, in: place) { return .action(action) }
        let starts = keys.filter { key in
            Self.shortcuts(in: place).contains { $0.keys.second != nil && $0.keys.first == key }
        }
        guard !starts.isEmpty else { return .none }
        pending = Pending(keys: starts, place: place, time: time)
        return .waitingForNextKey
    }

    /// The action of the first of these key sequences that has one.
    private static func action(for sequences: [KeySequence], in place: ShortcutPlace) -> AppAction? {
        let shortcuts = shortcuts(in: place)
        return sequences.lazy.compactMap { keys in shortcuts.first { $0.keys == keys }?.action }.first
    }

    private static func shortcuts(in place: ShortcutPlace) -> [(keys: KeySequence, action: AppAction)] {
        AppAction.allCases.flatMap { action in
            action.shortcuts.filter { $0.places.contains(place) }.map { ($0.keys, action) }
        }
    }
}
