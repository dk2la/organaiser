/// The hotkeys that work in every app. The shortcuts inside Organaiser are in `AppAction`.
public enum GlobalHotkey: String, CaseIterable, Identifiable, Sendable {
    /// Opens the panel over other apps and listens; pressed again it saves what was said.
    case capture
    /// Opens the dialog for a new Task.
    case newTask

    public var id: Self { self }

    public var title: String {
        switch self {
        case .capture: "Dictate"
        case .newTask: "New Task"
        }
    }

    /// Until the user chooses another. Spotlight has ⌘Space, launchers often ⌥Space, and macOS switches keyboard
    /// layouts with ⌃Space and ⌃⌥Space. A letter with Option alone types a character, two of the three modifiers with
    /// N are taken in Finder and other apps.
    public var defaultKeys: HotkeyKeys {
        switch self {
        case .capture: HotkeyKeys(keyCode: 49, modifiers: [.option, .shift])  // ⌥⇧Space
        case .newTask: HotkeyKeys(keyCode: 45, modifiers: [.control, .option, .command])  // ⌃⌥⌘N
        }
    }
}

/// The keys of a hotkey. macOS registers the place of the key on the keyboard, not what it types.
public struct HotkeyKeys: Hashable, Sendable {
    public let keyCode: Int
    public let modifiers: Set<KeyCombination.Modifier>

    public init(keyCode: Int, modifiers: Set<KeyCombination.Modifier>) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }
}

/// Where the hotkeys are kept and registered: macOS and the preferences in the app, `InMemoryHotkeySystem` in tests
/// and demos.
@MainActor
public protocol HotkeySystem: AnyObject {
    /// What the user chose, or the default; nil when the user removed it.
    func keys(for hotkey: GlobalHotkey) -> HotkeyKeys?
    func keep(_ keys: HotkeyKeys?, for hotkey: GlobalHotkey)
    /// Registers the keys that are kept for `hotkey`. Nothing else in this app may use the same ones.
    /// - Returns: false when macOS or another app uses them, as far as macOS tells.
    func listen(for hotkey: GlobalHotkey, onPress: @escaping @MainActor () -> Void) -> Bool
    func stopListening(for hotkey: GlobalHotkey)
}

/// A `HotkeySystem` that registers and keeps nothing outside this object.
public final class InMemoryHotkeySystem: HotkeySystem {
    public var takenByOtherApps: Set<HotkeyKeys> = []
    public private(set) var listening: [GlobalHotkey: @MainActor () -> Void] = [:]
    private var chosen: [GlobalHotkey: HotkeyKeys?] = [:]

    public init() {}

    public func keys(for hotkey: GlobalHotkey) -> HotkeyKeys? { chosen[hotkey] ?? hotkey.defaultKeys }

    public func keep(_ keys: HotkeyKeys?, for hotkey: GlobalHotkey) { chosen[hotkey] = .some(keys) }

    public func listen(for hotkey: GlobalHotkey, onPress: @escaping @MainActor () -> Void) -> Bool {
        listening[hotkey] = onPress
        return keys(for: hotkey).map { !takenByOtherApps.contains($0) } ?? true
    }

    public func stopListening(for hotkey: GlobalHotkey) { listening[hotkey] = nil }

    /// Does what pressing the keys in any app does.
    public func press(_ keys: HotkeyKeys) {
        for (hotkey, onPress) in listening where self.keys(for: hotkey) == keys { onPress() }
    }
}
