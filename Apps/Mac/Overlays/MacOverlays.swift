import OrganaiserCore
import OrganaiserDesign
import SwiftUI

extension View {
    /// Shows the panels that open over the whole window. They come and go without an animation: they are used from the
    /// keyboard, many times a day.
    func showsPanels(of actions: TaskActionsModel) -> some View {
        overlay { PanelHost(actions: actions) }
    }

    /// Shows the message of what an action did over everything else in the window.
    func showsToasts(of actions: TaskActionsModel) -> some View {
        overlay(alignment: .bottom) { ToastHost(actions: actions) }
    }
}

/// `.veil` with `.pop`: the window goes dim, and the panel that is open stands in its upper part. Escape and a click
/// beside the panel close it.
private struct PanelHost: View {
    let actions: TaskActionsModel

    private static let width: CGFloat = 620
    private static let margin: CGFloat = 16

    var body: some View {
        if let overlay = actions.overlay {
            GeometryReader { window in
                let top = window.size.height * 0.15
                ZStack(alignment: .top) {
                    ColorRole.overlay.color
                        .contentShape(Rectangle())
                        .onTapGesture { actions.closeOverlay() }
                        .accessibilityHidden(true)
                    panel(overlay, mostHeight: window.size.height - top - Self.margin)
                        .padding(1)  // The edge is a part of the box.
                        .frame(maxWidth: Self.width)
                        .popSurface()
                        .padding(.horizontal, Self.margin)
                        .padding(.top, top)
                        .onExitCommand { actions.perform(.clearSelection) }
                        .accessibilityElement(children: .contain)
                        .accessibilityAddTraits(.isModal)
                }
            }
            .ignoresSafeArea()
        }
    }

    @ViewBuilder
    private func panel(_ overlay: TaskActionsModel.Overlay, mostHeight: CGFloat) -> some View {
        switch overlay {
        case .palette: CommandPaletteView(palette: actions.palette, mostHeight: mostHeight)
        case .quickEntry: QuickEntryView(entry: actions.quickEntry)
        case .newProject: if let project = actions.newProject { NewProjectView(project: project) }
        case .shortcuts: ShortcutListView(mostHeight: mostHeight)
        }
    }
}

/// `#toast`
private struct ToastHost: View {
    let actions: TaskActionsModel
    private var tracker: TrackerModel { actions.tracker }

    var body: some View {
        Group {
            if let toast = actions.toasts.toast {
                ToastView(toast.text, button: toast.canUndo ? "Undo ⌘Z" : nil) { actions.undoToast() }
                    .id(toast.id)
                    .task {
                        AccessibilityNotification.Announcement(toast.text).post()
                        try? await _Concurrency.Task.sleep(for: .seconds(4.5))
                        if !_Concurrency.Task.isCancelled { actions.toasts.close(toast) }
                    }
            } else if let message = tracker.errorMessage {
                // Stays until the user has read it.
                ToastView(message, button: "Close") { tracker.errorMessage = nil }
            }
        }
        .padding(.horizontal, Spacing.xxLarge)
        .padding(.bottom, 18)
    }
}

private struct ToastView: View {
    let text: String
    let button: String?
    let action: () -> Void

    init(_ text: String, button: String?, action: @escaping () -> Void) {
        self.text = text
        self.button = button
        self.action = action
    }

    var body: some View {
        HStack(spacing: Spacing.largePlus) {
            Text(text).foregroundStyle(ColorRole.text.color)
            if let button {
                Button(button, action: action)
                    .buttonStyle(.plain)
                    .foregroundStyle(ColorRole.accent.color)
                    .fixedSize()
            }
        }
        .font(TextRole.body.font)
        .frame(minHeight: 21)
        .padding(.horizontal, 15)
        .padding(.vertical, 9)
        .popSurface(radius: 9)
    }
}
