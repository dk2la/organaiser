import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The one button at the bottom of the iPhone: a tap writes, holding it dictates. `EntryButtonModel` decides what that
/// means on each tab.
struct EntryButton: View {
    let model: EntryButtonModel
    @State private var size = CGSize.zero
    /// Falls back to false when the finger is lifted and also when the system takes it away.
    @GestureState private var isTouched = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        EntryButtonFace(isRecording: model.isHeld)
            .scaleEffect(model.isPressed && !reduceMotion ? 0.94 : 1)
            .opacity(model.isPressed && reduceMotion ? 0.8 : 1)
            .animation(.easeOut(duration: 0.15), value: model.isPressed)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($isTouched) { _, isTouched, _ in isTouched = true }
                    .onChanged { model.press(isInside: isInside($0.location)) }
                    .onEnded {
                        model.press(isInside: isInside($0.location))
                        model.release()
                    }
            )
            .onChange(of: isTouched) { if !isTouched { model.cancel() } }
            .sensoryFeedback(.impact, trigger: model.isHeld) { _, isHeld in isHeld }
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(model.tapAction.title)
            .accessibilityHint("Touch and hold to dictate a note.")
            .accessibilityAction { model.tap() }
            .accessibilityAction(named: AppAction.dictate.title) { model.dictate() }
    }

    /// With some room around the button, as buttons of the system have.
    private func isInside(_ point: CGPoint) -> Bool {
        CGRect(origin: .zero, size: size).insetBy(dx: -Spacing.xxLarge, dy: -Spacing.xxLarge).contains(point)
    }
}

extension View {
    /// Puts the button, or what looks like it, into its place above the tab bar.
    func inPlaceOfEntryButton() -> some View {
        padding(.trailing, EntryButtonPlace.floatingEdgeInset)
            .padding(.bottom, EntryButtonPlace.floatingBottomPadding)
    }

    /// Takes the button away while the keyboard is open: it would float above it, over what the user writes.
    func hiddenOverKeyboard() -> some View { modifier(HiddenOverKeyboard()) }
}

private struct HiddenOverKeyboard: ViewModifier {
    @State private var isKeyboardOpen = false

    func body(content: Content) -> some View {
        content
            .opacity(isKeyboardOpen ? 0 : 1)
            .allowsHitTesting(!isKeyboardOpen)
            .accessibilityHidden(isKeyboardOpen)
            .animation(.easeOut(duration: 0.15), value: isKeyboardOpen)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                isKeyboardOpen = true
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                isKeyboardOpen = false
            }
    }
}

extension EntryButton {
    /// How far above the safe area it ends, with some room.
    static let clearance = EntryButtonPlace.floatingBottomPadding + EntryButtonFace.diameter + Spacing.large
}
