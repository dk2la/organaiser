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

    /// Whether the user is working in the window, also in a menu over it; not in a sheet, which covers it.
    static var isInFront: Bool {
        guard NSApp.isActive, let window = NSApp.keyWindow?.base else { return false }
        return !window.isSheet && window.attachedSheet == nil
            && window.identifier?.rawValue.hasPrefix(MacScene.main) == true
    }
}

extension NSWindow {
    /// The window a menu or popover belongs to, or the window itself.
    var base: NSWindow {
        var window = self
        while !window.isSheet, let parent = window.parent { window = parent }
        return window
    }
}
