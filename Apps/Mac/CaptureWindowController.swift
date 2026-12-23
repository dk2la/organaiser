import AppKit
import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// Owns the Spotlight-style Capture window: a floating panel over any app, opened by the global
/// hotkey or the menu bar icon. What it does lives in `CaptureWindowModel`.
@MainActor
final class CaptureWindowController: NSObject, NSWindowDelegate {
    let model: CaptureWindowModel
    private var panel: CapturePanel?

    init(model: CaptureWindowModel) {
        self.model = model
        super.init()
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
        panel.show()
    }

    private func makePanel() -> CapturePanel {
        let panel = CapturePanel(content: CaptureWindowView(model: model.capture) { [weak self] in
            self?.panel?.close()
        })
        panel.delegate = self
        return panel
    }
}

/// With a hidden title bar, so that it can be closed and resized.
final class CapturePanel: FloatingPanel {
    init(content: some View) {
        super.init(
            size: NSSize(width: 680, height: 460), styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            content: content)
        title = "Capture"
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
    }

    /// Esc closes the window, as in Spotlight.
    override func cancelOperation(_ sender: Any?) {
        close()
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
