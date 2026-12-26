import OrganaiserCore
import OrganaiserDesign
import SwiftUI

extension View {
    /// Shows the message of what an action did over everything else in the window.
    /// - Parameter bottom: how far above the bottom edge it stands.
    func showsToasts(of actions: TaskActionsModel, bottom: CGFloat = 18) -> some View {
        overlay(alignment: .bottom) { ToastHost(actions: actions).padding(.bottom, bottom) }
    }
}

/// `#toast`
private struct ToastHost: View {
    let actions: TaskActionsModel
    private var tracker: TrackerModel { actions.tracker }

    #if os(macOS)
    private static let undoTitle = "Undo ⌘Z"
    #else
    private static let undoTitle = "Undo"
    #endif

    var body: some View {
        Group {
            if let toast = actions.toasts.toast {
                ToastView(toast.text, button: toast.canUndo ? Self.undoTitle : nil) { actions.undoToast() }
                    .id(toast.id)
                    .task {
                        AccessibilityNotification.Announcement(toast.text).post()
                        try? await _Concurrency.Task.sleep(for: .seconds(4.5))
                        if !_Concurrency.Task.isCancelled { actions.toasts.close(toast) }
                    }
            }
            #if os(macOS)
            // The iPhone's Tracker shows its errors itself.
            if actions.toasts.toast == nil, let message = tracker.errorMessage {
                // Stays until the user has read it.
                ToastView(message, button: "Close") { tracker.errorMessage = nil }
            }
            #endif
        }
        .padding(.horizontal, Spacing.xxLarge)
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
                    .buttonStyle(ToastButtonStyle())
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

/// `#toast button`. On the iPhone a finger hits it on the whole height of the message.
private struct ToastButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(ColorRole.accent.color)
            .opacity(configuration.isPressed ? 0.7 : 1)
            #if os(iOS)
            .frame(minWidth: ChipButtonStyle.touchHeight, minHeight: ChipButtonStyle.touchHeight)
            .padding(.vertical, -9)
            #endif
            .contentShape(Rectangle())
    }
}
