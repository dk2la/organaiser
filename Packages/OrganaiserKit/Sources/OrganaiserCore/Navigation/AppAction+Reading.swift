/// The actions and their keys as the user reads them.
extension AppAction {
    /// The keys of every shortcut as the user reads them, the main one first, e.g. `⌘N` and `C`.
    public var readableKeys: [String] {
        shortcuts.map(\.keys.description)
    }

    /// What a button for the action says when the pointer rests on it, e.g. "Change Status (S)".
    public var tooltip: String {
        ([name] + readableKeys.prefix(1).map { "(\($0))" }).joined(separator: " ")
    }

    /// The title without the dots of a menu item that asks for more.
    public var name: String { title.hasSuffix("…") ? String(title.dropLast()) : title }

    /// The keys for a menu item or a button: those with Command. A single key such as `S` is left to
    /// `ShortcutMatcher`, which knows whether the user is typing.
    public var menuKeys: KeyCombination? {
        shortcuts.lazy.map(\.keys).first { $0.second == nil && $0.first.modifiers.contains(.command) }?.first
    }
}
