import Observation

/// The hotkeys that work in every app, as Settings show and change them.
@MainActor
@Observable
public final class HotkeysModel {
    /// Why a hotkey may not work.
    public enum Problem: Hashable, Sendable {
        /// Another hotkey of this app has the same keys and keeps them.
        case sameAs(GlobalHotkey)
        case usedElsewhere

        public var message: String {
            switch self {
            case .sameAs(let other):
                "This is also the hotkey for \(other.title), which keeps it. Choose another one."
            case .usedElsewhere:
                "macOS or another app uses this hotkey too, so it may not open Organaiser. Choose another one, or "
                    + "change it there."
            }
        }
    }

    private var keys: [GlobalHotkey: HotkeyKeys] = [:]
    private var problems: [GlobalHotkey: Problem] = [:]
    @ObservationIgnored private let system: any HotkeySystem
    @ObservationIgnored private var onPress: (@MainActor (GlobalHotkey) -> Void)?

    public init(system: any HotkeySystem) {
        self.system = system
        for hotkey in GlobalHotkey.allCases { keys[hotkey] = system.keys(for: hotkey) }
    }

    /// Registers the hotkeys. Until then none works.
    public func start(onPress: @escaping @MainActor (GlobalHotkey) -> Void) {
        self.onPress = onPress
        register()
    }

    /// nil when the user removed the hotkey.
    public func keys(for hotkey: GlobalHotkey) -> HotkeyKeys? { keys[hotkey] }

    public func problem(with hotkey: GlobalHotkey) -> Problem? { problems[hotkey] }

    /// Why `hotkey` cannot have these keys, in user-facing English; nil when it can.
    public func whyNot(_ keys: HotkeyKeys, for hotkey: GlobalHotkey) -> String? {
        GlobalHotkey.allCases.first { $0 != hotkey && self.keys[$0] == keys }
            .map { "This is already the hotkey for \($0.title)." }
    }

    /// Changes the hotkey, or removes it with nil. Keys that `whyNot` objects to change nothing.
    public func set(_ keys: HotkeyKeys?, for hotkey: GlobalHotkey) {
        if let keys, whyNot(keys, for: hotkey) != nil { return }
        stop()
        system.keep(keys, for: hotkey)
        self.keys[hotkey] = keys
        register()
    }

    /// Looks again whether another app uses a hotkey: it may have started or quit since.
    public func checkAgain() { register() }

    private func stop() { GlobalHotkey.allCases.forEach(system.stopListening) }

    /// All of them again, because a change of one can solve the problem of another.
    private func register() {
        guard let onPress else { return }
        stop()
        var found: [GlobalHotkey: Problem] = [:]
        var used: [HotkeyKeys: GlobalHotkey] = [:]
        for hotkey in GlobalHotkey.allCases {
            guard let keys = keys[hotkey] else { continue }
            if let other = used[keys] {
                found[hotkey] = .sameAs(other)
            } else {
                used[keys] = hotkey
                if !system.listen(for: hotkey, onPress: { onPress(hotkey) }) { found[hotkey] = .usedElsewhere }
            }
        }
        problems = found
    }
}
