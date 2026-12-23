import AppKit
import KeyboardShortcuts
import OrganaiserCore
import OrganaiserDesign
import SwiftUI

extension KeyboardShortcuts.Name {
    /// The global hotkey that opens the Capture window from any app; changed in Settings > Capture.
    /// Default ⌥⇧Space (⌘Space is Spotlight, ⌥Space is taken by many launchers).
    /// Separate from the in-app menu shortcuts (`AppAction`), which work only inside Organaiser.
    static let captureWindow = Self("captureWindow", initial: .init(.space, modifiers: [.option, .shift]))
}

/// Owns the Spotlight-style Capture window: a floating panel over any app, opened by the global
/// hotkey or the menu bar icon. What it does lives in `CaptureWindowModel`.
@MainActor
final class CaptureWindowController: NSObject, NSWindowDelegate {
    let model: CaptureWindowModel
    private var panel: CapturePanel?

    init(model: CaptureWindowModel) {
        self.model = model
        super.init()
        // A demo next to the user's own Organaiser must not take its hotkey.
        guard AppAdapters.isLive else { return }
        KeyboardShortcuts.onKeyDown(for: .captureWindow) { [weak self] in
            self?.hotkeyPressed()
        }
    }

    /// The global hotkey: opens the window and records, or stops the recording under way.
    func hotkeyPressed() {
        showPanel()
        _Concurrency.Task { await model.hotkeyPressed() }
    }

    /// The menu bar icon's New Capture: opens the window and records.
    func open() {
        showPanel()
        _Concurrency.Task { await model.open() }
    }

    /// Esc or the close button.
    func windowWillClose(_ notification: Notification) {
        _Concurrency.Task { await model.close() }
    }

    private func showPanel() {
        let panel = panel ?? makePanel()
        self.panel = panel
        if !panel.isVisible { panel.placeOnActiveScreen() }
        panel.makeKeyAndOrderFront(nil)
    }

    private func makePanel() -> CapturePanel {
        let panel = CapturePanel(content: CaptureWindowView(model: model.capture) { [weak self] in
            self?.panel?.close()
        })
        panel.delegate = self
        return panel
    }
}

/// A floating panel that takes typing without bringing Organaiser's other windows forward, and
/// shows over full-screen apps on every Space.
final class CapturePanel: NSPanel {
    init(content: some View) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 680, height: 460),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false)
        title = "Capture"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
        contentView = NSHostingView(rootView: content)
    }

    override var canBecomeKey: Bool { true }

    /// Esc closes the window, as in Spotlight.
    override func cancelOperation(_ sender: Any?) {
        close()
    }

    /// Centered near the top of the screen with the mouse pointer, like Spotlight.
    func placeOnActiveScreen() {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else {
            center()
            return
        }
        let visible = screen.visibleFrame
        let origin = NSPoint(
            x: visible.midX - frame.width / 2,
            y: visible.maxY - visible.height * 0.2 - frame.height)
        setFrameOrigin(origin)
    }
}

/// The Capture window's content: the Capture sheet (record, live transcript, Proposals) and, when
/// nothing is recording, a field to type a Capture instead.
private struct CaptureWindowView: View {
    let model: CaptureModel
    let close: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                CaptureSheet(model: model, done: close)
                if !model.isRecording, !model.isFinishingRecording {
                    Form { TypedCaptureSection(model: model) }
                        .formStyle(.grouped)
                        .scrollDisabled(true)
                        .frame(height: 220)
                }
            }
        }
        .background(ColorRole.spotlight.color)
        .frame(minWidth: 520, minHeight: 360)
        .task {
            await model.load()
            await model.observeChanges()
        }
    }
}
