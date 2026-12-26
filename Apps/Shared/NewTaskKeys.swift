#if os(macOS)
import AppKit
import Carbon.HIToolbox
import OrganaiserCore
import OrganaiserDesign
import SwiftUI

extension View {
    /// The keys of the new-Task dialog that a text field would keep for itself: the property keys, `Esc` and Tab.
    /// Everything with Command except `⇧⌘M` belongs to the dialog's buttons.
    ///
    /// Whenever `titleVisits` changes the cursor goes to the end of the title: a field that gets the focus selects
    /// its text, and the next key would then replace what the user had left there.
    func newTaskKeys(
        model: NewTaskModel, titleVisits: Int, moveFocus: @escaping (_ back: Bool) -> Void
    ) -> some View {
        background(
            NewTaskKeys(model: model, titleVisits: titleVisits, moveFocus: moveFocus).accessibilityHidden(true))
    }
}

private struct NewTaskKeys: NSViewRepresentable {
    let model: NewTaskModel
    let titleVisits: Int
    let moveFocus: (Bool) -> Void

    func makeNSView(context: Context) -> NewTaskKeysView { NewTaskKeysView() }

    func updateNSView(_ view: NewTaskKeysView, context: Context) {
        (view.model, view.moveFocus) = (model, moveFocus)
        view.titleVisits = titleVisits
    }
}

/// Sees the keys of its window before the text that has the focus does. An open menu is a window of its own, so its
/// keys do not come here.
private final class NewTaskKeysView: NSView {
    var model: NewTaskModel?
    var moveFocus: (Bool) -> Void = { _ in }
    var titleVisits = 0 {
        didSet {
            // Once the title has the focus.
            if titleVisits != oldValue { DispatchQueue.main.async { [weak self] in self?.moveCursorToEnd() } }
        }
    }
    private var monitor: Any?

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        guard newWindow != nil else { return }
        // The app's own events only, on the main thread; it needs no permission.
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated { self?.takes(event) == true } ? nil : event
        }
    }

    private func moveCursorToEnd() {
        guard let text = window?.firstResponder as? NSTextView, text.isFieldEditor else { return }
        text.setSelectedRange(NSRange(location: (text.string as NSString).length, length: 0))
    }

    private func takes(_ event: NSEvent) -> Bool {
        guard let model, let window, event.window === window, window.isKeyWindow else { return false }
        let text = (window.firstResponder as? NSTextView).flatMap { $0.isEditable ? $0 : nil }
        // An input method uses Esc, Tab and Return for the word it is composing.
        if text?.hasMarkedText() == true { return false }
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        switch Int(event.keyCode) {
        case kVK_Escape where modifiers.isEmpty:
            if NoteTextEditor.needsEscape(in: window) { return false }
            model.escape()
            return true
        case kVK_Tab where modifiers.subtracting(.shift).isEmpty && !model.isAskingToSaveDraft:
            let isBack = modifiers.contains(.shift)
            if NoteTextEditor.needsTab(in: window, back: isBack) { return false }
            moveFocus(isBack)
            return true
        default:
            return model.press(PressedKey(event), isEditingText: text != nil)
        }
    }
}
#endif
