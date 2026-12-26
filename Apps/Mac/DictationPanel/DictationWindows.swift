import AppKit
import OrganaiserCore
import SwiftUI

/// Shows the panel over other apps and the card in the corner while there is something in them. What they do lives in
/// `DictationPanelModel`.
@MainActor
final class DictationWindows {
    private let model: DictationPanelModel
    private let hotkeys: HotkeysModel
    private var panel: DictationPanelWindow?
    private var card: LateResultsWindow?

    init(actions: TaskActionsModel, navigator: AppNavigator, hotkeys: HotkeysModel, mainWindow: MainWindow) {
        model = actions.dictationPanel
        self.hotkeys = hotkeys
        model.openMicrophoneSettings = {
            if let url = QuickEntryProblem.microphoneSettingsURL { NSWorkspace.shared.open(url) }
        }
        model.openVoiceSettings = {
            navigator.open(settings: .voice)
            mainWindow.show()
        }
        model.showMainWindow = { mainWindow.show() }
        model.late.isSeen = { MainWindow.isInFront && actions.shownNote == $0 }
        follow()
    }

    /// The hotkey, or the menu bar icon.
    func toggle() {
        model.toggle()
        if model.stage != nil { open() }
    }

    /// Shows and hides the windows with what is in the model, wherever that is changed.
    private func follow() {
        withObservationTracking {
            _ = (model.stage, model.late.pages.isEmpty)
        } onChange: { [weak self] in
            _Concurrency.Task { @MainActor in
                self?.update()
                self?.follow()
            }
        }
    }

    private func update() {
        if model.stage == nil {
            panel?.orderOut(nil)
        } else if panel?.isVisible != true {
            // What was said could not be saved after the panel was closed. The user is typing elsewhere by now.
            open(takesKeyboard: false)
        }
        if model.late.pages.isEmpty { card?.orderOut(nil) } else { showCard() }
    }

    private func open(takesKeyboard: Bool = true) {
        let panel = panel ?? DictationPanelWindow(model: model, hotkeys: hotkeys)
        self.panel = panel
        panel.show(takesKeyboard: takesKeyboard)
    }

    private func showCard() {
        let card = card ?? LateResultsWindow(model: model)
        self.card = card
        card.show(takesKeyboard: false)
    }

    #if DEBUG
    /// The panel, or the card when there is no panel, for a picture of the demo.
    var demoWindow: NSWindow? { [panel, card].compactMap(\.self).first { $0.isVisible } }

    /// Presses a key in the panel, which does not get those of an app in the background.
    func demoTakes(_ event: NSEvent) -> Bool { panel?.takes(event) ?? false }
    #endif
}

private final class DictationPanelWindow: ContentPanel {
    private let model: DictationPanelModel
    private var monitor: Any?

    init(model: DictationPanelModel, hotkeys: HotkeysModel) {
        self.model = model
        super.init(
            width: DictationPanelView.width,
            entrance: Entrance(offset: CGSize(width: 0, height: -6), scale: 0.985, duration: 0.16),
            content: DictationPanelView(panel: model, hotkeys: hotkeys))
        title = "Dictation"
        // The app's own events only, on the main thread; it needs no permission. The window lives as long as the app.
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated { self?.takes(event) == true } ? nil : event
        }
    }

    /// Where Quick entry is in the main window.
    override func topMargin(in visible: NSRect) -> CGFloat { visible.height * 0.15 - Self.margin }

    /// Sees a key before the field that has the focus does.
    func takes(_ event: NSEvent) -> Bool {
        guard event.window === self else { return false }
        let text = (firstResponder as? NSTextView).flatMap { $0.isEditable ? $0 : nil }
        // An input method uses Esc and Return for the word it is composing.
        if text?.hasMarkedText() == true { return false }
        return model.press(
            PressedKey(event), isTyping: text != nil || firstResponder is NSDatePicker, isRepeat: event.isARepeat)
    }

    /// Escape in a field that does not know it.
    override func cancelOperation(_ sender: Any?) { model.close() }
}

/// Never takes the keyboard, so the user goes on typing where they are.
private final class LateResultsWindow: ContentPanel {
    /// Between the card and the edges of the screen.
    private static let distance: CGFloat = 12

    init(model: DictationPanelModel) {
        super.init(
            width: LateResultsView.width, entrance: Entrance(offset: CGSize(width: 18, height: 0), duration: 0.22),
            content: LateResultsView(panel: model))
        title = "Dictated Notes"
        isMovableByWindowBackground = false
    }

    override var canBecomeKey: Bool { false }

    /// In the corner of the screen with the pointer.
    override func placeOnActiveScreen() {
        guard let screen = Self.activeScreen?.visibleFrame else { return }
        setFrameTopLeftPoint(NSPoint(
            x: screen.maxX - Self.distance + Self.margin - frame.width, y: screen.maxY - Self.distance + Self.margin))
    }
}
