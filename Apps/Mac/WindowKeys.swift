import AppKit
import Carbon.HIToolbox
import OrganaiserCore
import SwiftUI

extension View {
    /// Hands the keys pressed in this view's window to `actions`. The only place where the app looks at key events
    /// itself; what a key does is decided in `TaskActionsModel`.
    func sendsKeys(to actions: TaskActionsModel) -> some View {
        background(WindowKeys(actions: actions, page: actions.shownPage).accessibilityHidden(true))
    }
}

private struct WindowKeys: NSViewRepresentable {
    let actions: TaskActionsModel
    /// The Task whose page the user sees, as a whole page or a peek.
    let page: OrganaiserCore.Task.ID?

    func makeNSView(context: Context) -> WindowKeysView { WindowKeysView(actions: actions) }

    func updateNSView(_ view: WindowKeysView, context: Context) { view.pageChanged(to: page) }
}

/// Sees the keys of its window before the window does. A view that takes the focus instead would lose it with every
/// click elsewhere, and the menu bar cannot have single keys, which would then not reach a text field.
final class WindowKeysView: NSView {
    private let actions: TaskActionsModel
    private var monitor: Any?
    private var page: OrganaiserCore.Task.ID?

    init(actions: TaskActionsModel) {
        self.actions = actions
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Made in code only") }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil { stop() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, monitor == nil else { return }
        #if DEBUG
        Self.shown = self
        #endif
        // The app's own events only, on the main thread; it needs no permission.
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated { self?.takes(event) == true } ? nil : event
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    func takes(_ event: NSEvent) -> Bool {
        actions.press(PressedKey(event), isRepeat: event.isARepeat, target: target(of: event), at: event.timestamp)
    }

    #if DEBUG
    private static weak var shown: WindowKeysView?

    /// Presses a key for a picture of the demo, whose window stays in the background.
    static func demoTakes(_ event: NSEvent) -> Bool {
        shown?.isDemoKey = true
        return shown?.takes(event) ?? false
    }

    /// Runs the action with this name, such as `newProject`.
    static func demoPerforms(_ name: String) {
        AppAction.allCases.first { "\($0)" == name }.map { _ = shown?.actions.perform($0) }
    }

    /// Does what the menu bar does with a key; that of an app in the background does nothing.
    static func demoMenuTakes(_ event: NSEvent) {
        let keys = PressedKey(event).combinations
        let action = AppAction.allCases.first { $0.hasMenuItem && $0.menuKeys.map(keys.contains) == true }
        if let action { shown?.actions.perform(action) }
    }
    #endif
    private var isDemoKey = false

    private func target(of event: NSEvent) -> TaskActionsModel.KeyTarget {
        // The dialog for a new Task over other apps, a sheet and an open menu are windows of their own.
        guard let window, event.window === window, window.isKeyWindow || isDemoKey, window.attachedSheet == nil else {
            return .elsewhere
        }
        // A text field is edited in a shared text view. Text that can only be selected does not count.
        if let text = window.firstResponder as? NSTextView { return text.isEditable ? .text : .screen }
        return hasFocusedControl(window) ? .control : .screen
    }

    /// Whether Tab has moved the focus to a button or the like, which macOS allows with Keyboard navigation on. What
    /// scrolls or lists, and whatever this view is a part of, can have the focus without the user having put it there.
    private func hasFocusedControl(_ window: NSWindow) -> Bool {
        guard NSApp.isFullKeyboardAccessEnabled, let view = window.firstResponder as? NSView else { return false }
        return !isDescendant(of: view) && !(view is NSTableView) && !(view is NSScrollView) && !(view is NSClipView)
    }

    /// A page that appears must not start with the cursor in its title, where the next key would be typed.
    func pageChanged(to page: OrganaiserCore.Task.ID?) {
        guard page != self.page else { return }
        self.page = page
        guard page != nil else { return }
        DispatchQueue.main.async { [weak self] in self?.window?.makeFirstResponder(nil) }
    }
}

extension PressedKey {
    @MainActor
    init(_ event: NSEvent) {
        let flags = event.modifierFlags
        var modifiers: Set<KeyCombination.Modifier> = []
        if flags.contains(.command) { modifiers.insert(.command) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        if flags.contains(.option) { modifiers.insert(.option) }
        if flags.contains(.control) { modifiers.insert(.control) }
        self.init(
            keyCode: event.keyCode,
            character: event.characters(byApplyingModifiers: [])?.first,
            typed: event.charactersIgnoringModifiers?.first,
            modifiers: modifiers,
            isLatinLayout: Self.isLatinLayoutActive)
    }

    /// Whether the active layout types Latin letters; for an input method such as Pinyin, the layout under it.
    private static var isLatinLayoutActive: Bool {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let value = TISGetInputSourceProperty(source, kTISPropertyInputSourceIsASCIICapable) else { return true }
        return CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque(value).takeUnretainedValue())
    }
}
