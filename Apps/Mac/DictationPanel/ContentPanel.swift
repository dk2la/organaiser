import AppKit
import OrganaiserDesign
import SwiftUI

/// See-through apart from its content, which draws its own edge and shadow. The window is as high as that and keeps its
/// top edge where it is.
class ContentPanel: FloatingPanel {
    /// Room for the shadow.
    static let margin: CGFloat = 48

    private let opening = Opening()
    /// How high the content is, once it does not move any more.
    private var height: CGFloat = 0

    /// - Parameters:
    ///   - entrance: how far from its place, how large and for how long the content comes in.
    init(width: CGFloat, entrance: Entrance, content: some View) {
        super.init(
            size: NSSize(width: width + 2 * Self.margin, height: 200), styleMask: .borderless,
            content: EmptyView())
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        animationBehavior = .none
        let view = FirstMouseHostingView(rootView: AnyView(
            OpeningView(opening: opening, entrance: entrance) { content }
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: width)  // Also while there is nothing in it.
                .padding(Self.margin)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { [weak self] in self?.fit($0) }
                .frame(maxHeight: .infinity, alignment: .top)))
        view.sizingOptions = []
        contentView = view
    }

    override func show(takesKeyboard: Bool = true) {
        if !isVisible {
            opening.count += 1
            contentView?.layoutSubtreeIfNeeded()  // Not for a moment what it showed the last time.
        }
        super.show(takesKeyboard: takesKeyboard)
    }

    /// Makes room at once, and takes it back after the content has shrunk.
    private func fit(_ height: CGFloat) {
        self.height = height
        if height >= frame.height { return resize() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.resize() }
    }

    private func resize() {
        guard height != frame.height else { return }
        setFrame(NSRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height), display: true)
    }

    /// Its shadow may lie under the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    override func becomeKey() {
        super.becomeKey()
        opening.hasKeyboard = true
    }

    override func resignKey() {
        super.resignKey()
        opening.hasKeyboard = false
    }
}

/// How the content of a panel comes in (`@keyframes` of the prototype).
struct Entrance {
    let offset: CGSize
    var scale: CGFloat = 1
    let duration: TimeInterval
}

/// What the content has to know about its window.
@MainActor
@Observable
private final class Opening {
    /// Each time the window opens its content starts anew.
    var count = 0
    var hasKeyboard = false
}

private struct OpeningView<Content: View>: View {
    let opening: Opening
    let entrance: Entrance
    @ViewBuilder let content: Content

    var body: some View {
        content
            .modifier(ComingIn(entrance: entrance))
            .id(opening.count)
            .environment(\.hasKeyboard, opening.hasKeyboard)
    }
}

private struct ComingIn: ViewModifier {
    let entrance: Entrance
    @State private var isIn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let isThere = isIn || reduceMotion
        content
            .opacity(isThere ? 1 : 0)
            .scaleEffect(isThere ? 1 : entrance.scale, anchor: .center)
            .offset(isThere ? .zero : entrance.offset)
            .onAppear { withAnimation(.easeOut(duration: entrance.duration)) { isIn = true } }
    }
}

/// Takes a click right away, without a first one that only gives the window the keyboard.
private final class FirstMouseHostingView: NSHostingView<AnyView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
