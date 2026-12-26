import AppKit
import SwiftUI

extension View {
    /// Like `onHover`, also in a window that does not have the keyboard and while another app is in front, where
    /// SwiftUI does not look.
    func hoversAnywhere(_ action: @escaping (Bool) -> Void) -> some View {
        background(HoverArea(action: action).accessibilityHidden(true))
    }
}

private struct HoverArea: NSViewRepresentable {
    let action: (Bool) -> Void

    func makeNSView(context: Context) -> HoverAreaView { HoverAreaView() }
    func updateNSView(_ view: HoverAreaView, context: Context) { view.action = action }
}

private final class HoverAreaView: NSView {
    var action: (Bool) -> Void = { _ in }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { action(true) }
    override func mouseExited(with event: NSEvent) { action(false) }
}
