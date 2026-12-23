import AppKit
import Carbon.HIToolbox
import KeyboardShortcuts
import OrganaiserCore

/// The hotkeys as macOS knows them, kept in the user's preferences. Make one only in the running app on the user's
/// data: already its creation writes the defaults, and a demo beside the user's own Organaiser must not take its
/// hotkeys.
@MainActor
final class SystemHotkeys: HotkeySystem {
    private let names: [GlobalHotkey: KeyboardShortcuts.Name]
    private var onPress: [GlobalHotkey: @MainActor () -> Void] = [:]

    init() {
        names = Dictionary(uniqueKeysWithValues: GlobalHotkey.allCases.map { hotkey in
            (hotkey, KeyboardShortcuts.Name(hotkey.preferenceName, initial: hotkey.defaultKeys.shortcut))
        })
        for (hotkey, name) in names {
            KeyboardShortcuts.disable(name)  // Until `listen`.
            KeyboardShortcuts.onKeyDown(for: name) { [weak self] in self?.onPress[hotkey]?() }
        }
    }

    func keys(for hotkey: GlobalHotkey) -> HotkeyKeys? {
        names[hotkey].flatMap(KeyboardShortcuts.getShortcut).map(HotkeyKeys.init)
    }

    func keep(_ keys: HotkeyKeys?, for hotkey: GlobalHotkey) {
        guard let name = names[hotkey] else { return }
        KeyboardShortcuts.setShortcut(keys?.shortcut, for: name)
    }

    func listen(for hotkey: GlobalHotkey, onPress: @escaping @MainActor () -> Void) -> Bool {
        guard let name = names[hotkey], let shortcut = KeyboardShortcuts.getShortcut(for: name) else { return true }
        let isFree = !shortcut.isTakenBySystem && Self.isFree(shortcut)
        self.onPress[hotkey] = onPress
        // Also when it is not free: macOS lets several apps listen to the same keys, and this one may still get them.
        KeyboardShortcuts.enable(name)
        return isFree && KeyboardShortcuts.isEnabled(for: name)
    }

    func stopListening(for hotkey: GlobalHotkey) {
        onPress[hotkey] = nil
        if let name = names[hotkey] { KeyboardShortcuts.disable(name) }
    }

    /// Whether no other app has the keys. An ordinary registration succeeds although another app has them; asking for
    /// them exclusively, for a moment, does not.
    private static func isFree(_ shortcut: KeyboardShortcuts.Shortcut) -> Bool {
        var registered: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(shortcut.carbonKeyCode), UInt32(shortcut.carbonModifiers),
            EventHotKeyID(signature: 0x4F52_4741, id: 1),  // "ORGA"
            GetEventDispatcherTarget(), OptionBits(kEventHotKeyExclusive), &registered)
        if let registered { UnregisterEventHotKey(registered) }
        return status == noErr
    }
}

private extension GlobalHotkey {
    /// The names of the preferences. Never change them, or the user's choice is lost.
    var preferenceName: String {
        switch self {
        case .capture: "captureWindow"
        case .newTask: "newTaskDialog"
        }
    }
}

extension HotkeyKeys {
    init(_ shortcut: KeyboardShortcuts.Shortcut) {
        let modifiers = Self.flags.filter { shortcut.modifiers.contains($0.value) }.keys
        self.init(keyCode: shortcut.carbonKeyCode, modifiers: Set(modifiers))
    }

    var shortcut: KeyboardShortcuts.Shortcut {
        let flags = modifiers.reduce(into: NSEvent.ModifierFlags()) { $0.formUnion(Self.flags[$1] ?? []) }
        return KeyboardShortcuts.Shortcut(
            carbonKeyCode: keyCode, carbonModifiers: KeyboardShortcuts.Shortcut(.a, modifiers: flags).carbonModifiers)
    }

    /// As a menu shows them in the active keyboard layout, e.g. "⌥⇧Space".
    @MainActor var text: String { shortcut.description }

    private static var flags: [KeyCombination.Modifier: NSEvent.ModifierFlags] {
        [.control: .control, .option: .option, .shift: .shift, .command: .command]
    }
}

extension AppAdapters {
    /// A demo registers no hotkeys and leaves the preferences alone.
    @MainActor
    static func makeHotkeys() -> any HotkeySystem { isLive ? SystemHotkeys() : InMemoryHotkeySystem() }
}
