import AppKit
import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// Shows the dialog for a new Task over any app, opened by the global hotkey or the menu bar icon. What it does lives
/// in `NewTaskWindowModel`.
@MainActor
final class NewTaskWindowController {
    let model: NewTaskWindowModel
    private var panel: NewTaskPanel?

    init(model: NewTaskWindowModel) {
        self.model = model
    }

    func open() {
        model.open(isMainWindowInFront: Self.isMainWindowInFront)
        guard model.newTask != nil else { return }  // It is open in the main window.
        let panel = panel ?? makePanel()
        self.panel = panel
        panel.show()
    }

    private func makePanel() -> NewTaskPanel {
        // It lives as long as the app, and so does the observer.
        NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.leaveIfClickedAway() }
        }
        return NewTaskPanel(content: NewTaskPanelView(model: model) { [weak self] in self?.panel?.orderOut(nil) })
    }

    /// Any window may have lost the keyboard: a property menu is a window of its own, and a click elsewhere closes it
    /// without giving the keyboard back to the dialog. Where the keyboard went is known only a moment later.
    private func leaveIfClickedAway() {
        guard panel?.isVisible == true else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self, let panel, panel.isVisible, NSApp.keyWindow?.base !== panel else { return }
            model.newTask?.leave()
        }
    }

    /// Whether the user is working in the main window, also in a menu over it; not in a sheet, which covers it.
    private static var isMainWindowInFront: Bool {
        guard NSApp.isActive, let window = NSApp.keyWindow?.base else { return false }
        return !window.isSheet && window.attachedSheet == nil
            && window.identifier?.rawValue.hasPrefix(MacScene.main) == true
    }
}

private extension NSWindow {
    /// The window a menu or popover belongs to, or the window itself.
    var base: NSWindow {
        var window = self
        while !window.isSheet, let parent = window.parent { window = parent }
        return window
    }
}

/// See-through apart from the dialog, which draws its own edge and shadow and grows with its text.
private final class NewTaskPanel: FloatingPanel {
    init(content: some View) {
        super.init(size: NewTaskPanelView.size, styleMask: .borderless, content: content)
        title = "New Task"
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
    }

    /// Higher up on a small screen, so that the longest dialog fits.
    override func topMargin(in visible: NSRect) -> CGFloat {
        min(super.topMargin(in: visible), max(0, visible.height - frame.height))
    }
}

struct NewTaskPanelView: View {
    let model: NewTaskWindowModel
    let close: () -> Void

    /// Room for the shadow around the dialog.
    private static let margin: CGFloat = 48
    static let size = NSSize(width: NewTaskDialog.width + 2 * margin, height: 720)

    var body: some View {
        ZStack(alignment: .top) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { model.newTask?.leave() }
                .accessibilityHidden(true)
            if let newTask = model.newTask {
                NewTaskDialog(model: newTask)
                    .id(ObjectIdentifier(newTask))
                    .floats()
                    .padding(Self.margin)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        .showsEditorPanels()
        .onChange(of: model.newTask == nil) { _, isClosed in
            if isClosed { close() }
        }
    }
}
