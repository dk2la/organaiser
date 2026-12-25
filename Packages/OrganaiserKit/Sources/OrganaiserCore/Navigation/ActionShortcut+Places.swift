/// Short ways to say where a shortcut works.
extension ActionShortcut {
    static func on(
        _ places: Set<ShortcutPlace>, _ key: KeyCombination.Key, _ modifiers: Set<KeyCombination.Modifier> = []
    ) -> ActionShortcut {
        ActionShortcut(KeySequence(KeyCombination(key, modifiers)), in: places)
    }

    static func anywhere(
        _ key: KeyCombination.Key, _ modifiers: Set<KeyCombination.Modifier> = []
    ) -> ActionShortcut {
        on(Set(ShortcutPlace.allCases), key, modifiers)
    }

    /// Single keys and two-key shortcuts that work wherever the user is not typing.
    static func outsideDialogs(
        _ first: KeyCombination.Key, _ modifiers: Set<KeyCombination.Modifier> = [],
        then second: KeyCombination.Key? = nil
    ) -> ActionShortcut {
        ActionShortcut(
            KeySequence(KeyCombination(first, modifiers), second.map { KeyCombination($0) }),
            in: Set(ShortcutPlace.allCases).subtracting([.dialog]))
    }

    /// On every screen that lists something to move through.
    static func items(_ key: KeyCombination.Key) -> ActionShortcut {
        on([.list, .board, .notes, .elsewhere], key)
    }

    /// On every page of the Tracker and in Notes, which are kept and undone together.
    static func trackerData(
        _ key: KeyCombination.Key, _ modifiers: Set<KeyCombination.Modifier> = []
    ) -> ActionShortcut {
        on([.list, .board, .openTask, .trackerPage, .notes], key, modifiers)
    }

    /// On the list and the board.
    static func overview(
        _ key: KeyCombination.Key, _ modifiers: Set<KeyCombination.Modifier> = []
    ) -> ActionShortcut {
        on([.list, .board], key, modifiers)
    }

    /// On the list, the board and an open Task.
    static func tracker(
        _ key: KeyCombination.Key, _ modifiers: Set<KeyCombination.Modifier> = []
    ) -> ActionShortcut {
        on([.list, .board, .openTask], key, modifiers)
    }

    /// On every screen but Notes and the Calendar, which create something else.
    static func whereNothingElseIsCreated(_ key: KeyCombination.Key) -> ActionShortcut {
        on([.list, .board, .openTask, .trackerPage, .capture, .elsewhere], key)
    }

    /// Two keys, one after the other.
    static func tracker(_ first: KeyCombination.Key, then second: KeyCombination.Key) -> ActionShortcut {
        ActionShortcut(KeySequence(KeyCombination(first), KeyCombination(second)), in: [.list, .board, .openTask])
    }

    /// Everywhere a property of a Task can be set, the dialog for a new Task included.
    static func property(
        _ key: KeyCombination.Key, _ modifiers: Set<KeyCombination.Modifier> = []
    ) -> ActionShortcut {
        on([.list, .board, .openTask, .dialog], key, modifiers)
    }
}
