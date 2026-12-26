import OrganaiserCore
import OrganaiserDesign
import SwiftUI
import UIKit

extension View {
    /// Shows quick entry over the whole app.
    func showsQuickEntry(_ entry: QuickEntryModel) -> some View {
        background { QuickEntryWindow(entry: entry, isOpen: entry.isOpen).accessibilityHidden(true) }
    }
}

/// Shows quick entry in a window of its own over the app's, as `NewTaskSheet` does. Siri, the Action Button and Control
/// Center start a dictation whatever is open there, and the user must never be recorded behind a sheet.
private struct QuickEntryWindow: UIViewRepresentable {
    let entry: QuickEntryModel
    let isOpen: Bool

    func makeUIView(context: Context) -> QuickEntryAnchor { QuickEntryAnchor(entry: entry) }

    func updateUIView(_ anchor: QuickEntryAnchor, context: Context) { anchor.isOpen = isOpen }
}

/// An invisible view that knows in which scene the window belongs.
private final class QuickEntryAnchor: UIView {
    private let entry: QuickEntryModel
    private var overlay: UIWindow?
    var isOpen = false { didSet { update() } }

    init(entry: QuickEntryModel) {
        self.entry = entry
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used") }

    /// At launch a dictation can be asked for before there is a window.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        update()
    }

    private func update() {
        if isOpen, overlay == nil, let scene = window?.windowScene {
            open(in: scene)
        } else if !isOpen, let overlay {
            close(overlay)
        }
    }

    private func open(in scene: UIWindowScene) {
        let content = UIHostingController(rootView: PhoneQuickEntry(entry: entry).tint(ColorRole.accent.color))
        content.view.backgroundColor = .clear
        let overlay = UIWindow(windowScene: scene)
        overlay.windowLevel = .normal + 2  // Over the dialog for a new Task.
        overlay.backgroundColor = .clear
        overlay.accessibilityViewIsModal = true
        overlay.rootViewController = content
        overlay.makeKeyAndVisible()
        self.overlay = overlay
        UIAccessibility.post(notification: .screenChanged, argument: content.view)
    }

    /// The panel is empty at once. What was on the screen fades away in its place.
    private func close(_ overlay: UIWindow) {
        let picture = overlay.snapshotView(afterScreenUpdates: false)
        overlay.endEditing(true)
        overlay.isHidden = true
        self.overlay = nil
        window?.makeKey()
        guard let picture, let window else { return }
        picture.isUserInteractionEnabled = false
        window.addSubview(picture)
        UIView.animate(withDuration: 0.15, delay: 0, options: .curveEaseOut) {
            picture.alpha = 0
        } completion: { _ in
            picture.removeFromSuperview()
        }
    }
}
