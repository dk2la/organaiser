import AppKit

/// The app's main window, for what is started from any app: the menu bar icon and the global hotkeys.
@MainActor
final class MainWindow {
    /// Opens the window after it was closed, which only SwiftUI can do; the menu bar icon, which is always there, says
    /// how.
    var openAgain: (() -> Void)?

    /// Brings the window forward, wherever it is.
    func show() {
        let window = NSApp.windows.first { window in
            window.identifier?.rawValue.hasPrefix(MacScene.main) == true
                && (window.isVisible || window.isMiniaturized || NSApp.isHidden)
        }
        if let window { window.makeKeyAndOrderFront(nil) } else { openAgain?() }
        NSApp.activate()
    }
}
