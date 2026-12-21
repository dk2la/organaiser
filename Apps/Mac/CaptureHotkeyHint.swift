import Foundation
import KeyboardShortcuts
import Observation

/// The Capture hotkey as the sidebar's Capture button shows it, e.g. "⌥⇧Space". It follows the user's
/// choice in Settings > Capture and is nil when the hotkey is cleared.
@MainActor
@Observable
final class CaptureHotkeyHint {
    private(set) var text: String?
    @ObservationIgnored private var observer: (any NSObjectProtocol)?

    init() {
        text = Self.current
        // The library posts this when any shortcut changes; its name constant is not public.
        observer = NotificationCenter.default.addObserver(
            forName: Notification.Name("KeyboardShortcuts_shortcutByNameDidChange"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.text = Self.current }
        }
    }

    private static var current: String? {
        KeyboardShortcuts.getShortcut(for: .captureWindow)?.description
    }
}
