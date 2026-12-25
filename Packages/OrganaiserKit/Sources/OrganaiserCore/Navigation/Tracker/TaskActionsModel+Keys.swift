/// What a key pressed in the main window does.
extension TaskActionsModel {
    /// What a pressed key is meant for, as far as the window can tell.
    public enum KeyTarget: Hashable, Sendable {
        /// The screen of the main window.
        case screen
        /// Text that is being edited in the main window.
        case text
        /// A button or another control of the main window that has the keyboard focus.
        case control
        /// Something else: a dialog, a menu, another window, or the main window while it is in the background.
        case elsewhere
    }

    /// Where the user is, which decides what the keys do.
    var keyPlace: ShortcutPlace {
        if navigator.openTask != nil { return .openTask }
        guard navigator.path.isEmpty else { return navigator.selectedArea == .tracker ? .trackerPage : .elsewhere }
        return switch navigator.selectedArea {
        case .tracker: selection.layout == .list ? .list : .board
        case .calendar: .calendar
        case .notes: .notes
        case .capture: .capture
        case .activityLog, .trash, nil: .elsewhere
        }
    }

    /// The screen of another Area, while the user sees it.
    var shownScreen: (any ScreenActions)? {
        guard navigator.path.isEmpty, let screen, screen.area == navigator.selectedArea else { return nil }
        return screen
    }

    /// Whether the Tracker's list, with its highlight and selection, is out of sight in another Area.
    var isInOtherArea: Bool { navigator.selectedArea != .tracker && navigator.openTask == nil }

    /// Handles a pressed key. False when it has no meaning here and goes on to whoever wants it.
    /// - Parameters:
    ///   - isRepeat: whether the key is being held down.
    ///   - time: when it was pressed, in seconds of any steady clock.
    public func press(
        _ key: PressedKey, isRepeat: Bool = false, target: KeyTarget = .screen, at time: Double
    ) -> Bool {
        // The list of shortcuts has no text, whatever had the keyboard before it.
        let target = overlay == .shortcuts && target == .text ? .screen : target
        let isForControl = target == .control && Self.controlKeys.contains { key.combinations.contains($0) }
        guard target == .screen || target == .control, !isForControl, newTask == nil else {
            _ = matcher.press(key, in: keyPlace, isEditingText: true, at: time)  // Ends a started G then M.
            guard target == .text, newTask == nil, !hasOpenMenu else { return false }
            return pressInText(key, isRepeat: isRepeat)
        }
        update()
        if hasOpenMenu { return pressUnderMenu(key) }
        if let undo = AppAction.undo.menuKeys, key.combinations.contains(undo), !isRepeat, undoToast() { return true }
        let match: ShortcutMatcher.Match
        if isRepeat {
            var other = ShortcutMatcher()  // A held key is no second key of a two-key shortcut.
            match = other.press(key, in: keyPlace, at: time)
        } else {
            match = matcher.press(key, in: keyPlace, at: time)
        }
        switch match {
        case .none: return false
        case .waitingForNextKey, .cancelled: return true
        case .action(let action):
            if key.modifiers.contains(.command), action.hasMenuItem { return false }
            if isRepeat, !action.repeatsWhileHeld { return true }
            return perform(action)
        }
    }

    /// The few keys that act while a text is edited: those the shown screen names, and the one that goes from a field
    /// of the Task page to that for a subtask.
    private func pressInText(_ key: PressedKey, isRepeat: Bool) -> Bool {
        var actions = shownScreen?.actionsWhileTyping ?? []
        if activePage != nil { actions.append(.addSubtask) }
        let pressed = actions.first { $0.menuKeys.map(key.combinations.contains) == true }
        guard let pressed else { return false }
        return isRepeat || perform(pressed)
    }

    /// What presses the control that has the focus, or changes what it shows.
    private static let controlKeys: [KeyCombination] = [
        KeyCombination(.space), KeyCombination(.return), KeyCombination(.upArrow), KeyCombination(.downArrow),
        KeyCombination(.leftArrow), KeyCombination(.rightArrow)
    ]

    private var hasOpenMenu: Bool {
        menu != nil || isOpeningMenu || filterMenu != nil || isShowingDisplayOptions || overlay != nil
            || activePage?.openMenu != nil
    }

    /// A key that reaches the window while a menu or a panel is open was typed before that took over the keyboard.
    /// It must not act on the Tasks; Escape still closes the menu, and keys with Command go to the menu bar. While
    /// quick entry listens its text takes no keys, so they end the dictation here.
    private func pressUnderMenu(_ key: PressedKey) -> Bool {
        if quickEntry.isListening {
            if key.combinations.contains(KeyCombination(.return)) { quickEntry.save(); return true }
            if key.combinations.contains(KeyCombination(.return, [.command])) {
                quickEntry.save(finds: true)
                return true
            }
            if AppAction.dictate.shortcuts.contains(where: { key.combinations.contains($0.keys.first) }) {
                quickEntry.stopDictation()
                return true
            }
        }
        if key.combinations.contains(KeyCombination(.escape)) { return perform(.clearSelection) }
        // The list of shortcuts scrolls.
        let isArrow = [.upArrow, .downArrow].contains { key.combinations.contains(KeyCombination($0)) }
        if overlay == .shortcuts, isArrow { return false }
        return !key.modifiers.contains(.command)
    }
}
