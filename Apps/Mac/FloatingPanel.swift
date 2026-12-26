import AppKit
import SwiftUI

/// A window over any app, also a full-screen one, on every Space. It takes typing without activating Organaiser, so
/// the main window stays where it is, and closing it leaves the user in the app they came from.
class FloatingPanel: NSPanel {
    init(size: NSSize, styleMask: NSWindow.StyleMask, content: some View) {
        super.init(
            contentRect: NSRect(origin: .zero, size: size), styleMask: styleMask.union(.nonactivatingPanel),
            backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        contentView = NSHostingView(rootView: content)
    }

    override var canBecomeKey: Bool { true }

    /// Shows the panel, where it is if it is open, and gives it the keyboard.
    func show(takesKeyboard: Bool = true) {
        if !isVisible { placeOnActiveScreen() }
        if takesKeyboard { makeKeyAndOrderFront(nil) } else { orderFrontRegardless() }
    }

    /// How far below the top of the screen it opens, like Spotlight.
    func topMargin(in visible: NSRect) -> CGFloat { visible.height * 0.2 }

    /// Centered near the top of the screen with the mouse pointer.
    func placeOnActiveScreen() {
        guard let screen = Self.activeScreen else {
            center()
            return
        }
        let visible = screen.visibleFrame
        setFrameOrigin(NSPoint(
            x: visible.midX - frame.width / 2, y: visible.maxY - topMargin(in: visible) - frame.height))
    }

    /// The screen with the mouse pointer.
    static var activeScreen: NSScreen? {
        NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    }
}
