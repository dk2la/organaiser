import OrganaiserCore
import SwiftUI

extension KeyCombination {
    /// The SwiftUI form of the shortcut.
    var keyboardShortcut: KeyboardShortcut {
        var eventModifiers: EventModifiers = []
        if modifiers.contains(.command) { eventModifiers.insert(.command) }
        if modifiers.contains(.control) { eventModifiers.insert(.control) }
        if modifiers.contains(.option) { eventModifiers.insert(.option) }
        if modifiers.contains(.shift) { eventModifiers.insert(.shift) }
        let keyEquivalent: KeyEquivalent = switch key {
        case .character(let character): KeyEquivalent(character)
        case .leftArrow: .leftArrow
        case .rightArrow: .rightArrow
        case .upArrow: .upArrow
        case .downArrow: .downArrow
        case .return: .return
        case .space: .space
        case .escape: .escape
        case .delete: .delete
        }
        return KeyboardShortcut(keyEquivalent, modifiers: eventModifiers)
    }
}

extension View {
    /// Gives a control the action's shortcut with Command from `AppAction`, the app's one list of shortcuts.
    func keyboardShortcut(_ action: AppAction) -> some View {
        keyboardShortcut(action.menuKeys?.keyboardShortcut)
    }

    /// The action's shortcut on a screen button whose Mac shortcut lives in the menu bar instead
    /// (see `OrganaiserCommands`), so the two never compete. On the iPhone (hardware keyboard) the button keeps it.
    @ViewBuilder
    func screenShortcutOutsideTheMac(_ action: AppAction) -> some View {
        #if os(macOS)
        self
        #else
        keyboardShortcut(action)
        #endif
    }

    /// Reacts to a menu command's request for this Area: when the screen appears and whenever a request arrives.
    func onAreaRequest(_ navigator: AppNavigator?, perform: @escaping (AppNavigator) async -> Void) -> some View {
        task(id: navigator?.request) {
            if let navigator, navigator.request != nil { await perform(navigator) }
        }
    }
}

/// What the Go menu's Calendar items do in the shown week or month view. Published by the view
/// only while no editor or dialog is open, so ⌘← and ⌘→ never take a text field's keys.
struct CalendarNavigation {
    /// "Week" or "Month", for the menu titles.
    let unit: String
    let showToday: () -> Void
    let showPrevious: () -> Void
    let showNext: () -> Void
}

extension FocusedValues {
    /// The navigator of the focused Mac window, for the menu commands.
    @Entry var appNavigator: AppNavigator?
    @Entry var calendarNavigation: CalendarNavigation?
}
