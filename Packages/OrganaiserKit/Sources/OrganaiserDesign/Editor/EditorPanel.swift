#if canImport(AppKit)
import AppKit
import OrganaiserCore
import SwiftUI

/// Shows the menu of blocks, or the field for the address of a link, below the line it is about. It appears in the
/// `EditorPanelLayer` of the window, so that no scrolling page or dialog cuts it off, and the menu never takes the
/// keyboard from the text.
@MainActor
final class EditorPanel {
    /// The one that is on the screen.
    private(set) static weak var shown: EditorPanel?

    private weak var view: NoteTextView?
    private weak var layer: EditorPanelLayer.Model?
    private var size = CGSize.zero
    /// The line it is below.
    private var line = 0
    private var observer: (any NSObjectProtocol)?

    init(view: NoteTextView) { self.view = view }

    /// - Returns: false when the window has no layer for it.
    @discardableResult
    func show(_ content: some View, size: CGSize, line index: Int) -> Bool {
        guard let window = view?.window, let layer = EditorPanelLayer.Model.layer(of: window) else { return false }
        if self.layer !== layer {
            close()
            self.layer = layer
            followScrolling()
        }
        (self.size, line) = (size, index)
        layer.content = AnyView(content)
        place()
        Self.shown = self
        return true
    }

    func isShown(in window: NSWindow) -> Bool { layer != nil && view?.window === window }

    func close() {
        if layer != nil { layer?.content = nil }
        layer = nil
        observer.map(NotificationCenter.default.removeObserver)
        observer = nil
    }

    /// `slash()`: at the left of the block and 4 points below it, but never out of the window.
    private func place() {
        guard let view, let layer, let window = layer.anchor, line < view.page.document.lines.count else { return }
        var block = view.layout.rect(ofLine: line)
        block.origin.x = EditorLine(line, in: view.page.document).edge
        let place = window.convert(block, from: view)
        layer.position = CGPoint(
            x: max(0, min(place.minX, window.bounds.width - size.width - 10)),
            y: EditorLayoutManager.onPixel(max(0, min(place.maxY + 4, window.bounds.height - size.height - 10))))
    }

    private func followScrolling() {
        guard let page = view?.enclosingScrollView?.contentView else { return }
        page.postsBoundsChangedNotifications = true
        observer = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: page, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.place() } }
    }
}

extension View {
    /// Gives the text editors in this window, whose root this is, a place for the menu of blocks and the field for a
    /// link. Without it they have neither.
    public func showsEditorPanels() -> some View { modifier(EditorPanelLayer()) }
}

struct EditorPanelLayer: ViewModifier {
    @MainActor @Observable
    final class Model {
        var content: AnyView?
        /// From the top left of the anchor.
        var position = CGPoint.zero
        /// As large as the layer.
        @ObservationIgnored fileprivate(set) weak var anchor: NSView?

        @ObservationIgnored private static let all = NSHashTable<Model>.weakObjects()

        init() { Self.all.add(self) }

        static func layer(of window: NSWindow) -> Model? { all.allObjects.first { $0.anchor?.window === window } }
    }

    @State private var model = Model()

    func body(content: Content) -> some View {
        content.overlay(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                EditorPanelAnchor(model: model)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                if let panel = model.content {
                    panel.offset(x: model.position.x, y: model.position.y)
                }
            }
        }
    }
}

/// Says where the layer is.
private struct EditorPanelAnchor: NSViewRepresentable {
    let model: EditorPanelLayer.Model

    final class FlippedView: NSView {
        override var isFlipped: Bool { true }
    }

    func makeNSView(context: Context) -> FlippedView {
        let view = FlippedView()
        model.anchor = view
        return view
    }

    func updateNSView(_ view: FlippedView, context: Context) {}
}
#endif
