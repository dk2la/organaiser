import OrganaiserCore
import OrganaiserDesign
import SwiftUI
import UIKit

/// Shows the dialog for a new Task as a sheet in a window of its own over the app's window. So it opens at once from
/// the Home Screen, Control Center or Siri too, whatever is on the screen: a view can show only one sheet at a time,
/// and what the user has open there, such as an unsaved Event, stays as it is.
struct NewTaskSheet: UIViewRepresentable {
    @Binding var model: NewTaskModel?

    func makeUIView(context: Context) -> NewTaskSheetAnchor { NewTaskSheetAnchor() }

    func updateUIView(_ anchor: NewTaskSheetAnchor, context: Context) {
        anchor.show(model) { closed in
            if model === closed { model = nil }
        }
    }
}

/// An invisible view that knows in which scene the sheet belongs, and opens and closes it. A change that comes during
/// an animation waits for its end.
final class NewTaskSheetAnchor: UIView, UISheetPresentationControllerDelegate {
    private var wanted: NewTaskModel?
    private var didClose: (NewTaskModel) -> Void = { _ in }
    private var shown: NewTaskModel?
    private var overlay: UIWindow?
    private var isAnimating = false

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not used") }

    func show(_ model: NewTaskModel?, didClose: @escaping (NewTaskModel) -> Void) {
        wanted = model
        self.didClose = didClose
        update()
    }

    /// At launch a Task can be asked for before there is a window.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        update()
    }

    private func update() {
        guard !isAnimating, shown !== wanted else { return }
        if shown != nil {
            isAnimating = true
            overlay?.rootViewController?.dismiss(animated: true) { [weak self] in self?.finishClosing() }
        } else if let wanted, let scene = window?.windowScene {
            open(wanted, in: scene)
        }
    }

    private func open(_ model: NewTaskModel, in scene: UIWindowScene) {
        let overlay = overlay ?? makeOverlay(in: scene)
        self.overlay = overlay
        // It is in a window of its own, which does not have the color of the app.
        let dialog = NewTaskDialog(model: model) { [weak self] in self?.didClose(model) }.tint(ColorRole.accent.color)
        let sheet = UIHostingController(rootView: dialog)
        sheet.sheetPresentationController?.delegate = self
        (shown, isAnimating) = (model, true)
        overlay.rootViewController?.present(sheet, animated: true) { [weak self] in
            self?.isAnimating = false
            self?.update()
        }
    }

    private func makeOverlay(in scene: UIWindowScene) -> UIWindow {
        let overlay = UIWindow(windowScene: scene)
        overlay.windowLevel = .normal + 1
        overlay.backgroundColor = .clear
        overlay.accessibilityViewIsModal = true
        overlay.rootViewController = UIViewController()
        overlay.makeKeyAndVisible()
        return overlay
    }

    private func finishClosing() {
        (shown, isAnimating) = (nil, false)
        if wanted == nil {
            overlay?.isHidden = true
            overlay = nil
            window?.makeKey()
        }
        update()
    }

    // MARK: Swiping the sheet away

    func presentationControllerShouldDismiss(_ presentationController: UIPresentationController) -> Bool {
        shown?.canLeave ?? true
    }

    /// The text would be lost, so this asks about it.
    func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {
        shown?.leave()
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        guard let shown else { return }
        shown.leave()
        if wanted === shown { wanted = nil }
        didClose(shown)
        finishClosing()
    }
}
