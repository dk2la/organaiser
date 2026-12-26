#if canImport(UIKit)
import OrganaiserCore
import SwiftUI

/// Shows the menu of blocks, or the field for the address of a link, next to the line it is about: below it, or above
/// it where the keyboard leaves no room. It is over everything in the window, so that no scrolling page cuts it off.
@MainActor
final class EditorPanel {
    private weak var view: NoteTextView?
    private var host: UIHostingController<AnyView>?
    private var size = CGSize.zero
    /// The line it is next to.
    private var line = 0
    private var scrolling: NSKeyValueObservation?
    private var keyboard: (any NSObjectProtocol)?

    init(view: NoteTextView) { self.view = view }

    var isShown: Bool { host != nil }

    /// - Parameter size: as much as it takes when there is room for it. The content fills what it gets.
    /// - Returns: false while the text is not on the screen.
    @discardableResult
    func show(_ content: some View, size: CGSize, line index: Int) -> Bool {
        guard let window = view?.window else { return false }
        (self.size, line) = (size, index)
        let content = AnyView(content.tint(ColorRole.accent.color))
        if let host {
            host.rootView = content
        } else {
            let host = UIHostingController(rootView: content)
            host.view.backgroundColor = .clear
            host.safeAreaRegions = []
            window.addSubview(host.view)
            self.host = host
            follow()
        }
        place()
        return true
    }

    /// For VoiceOver, which otherwise does not know that something appeared.
    func readAloud() { UIAccessibility.post(notification: .layoutChanged, argument: host?.view) }

    func close() {
        host?.view.removeFromSuperview()
        host = nil
        scrolling = nil
        keyboard.map(NotificationCenter.default.removeObserver)
        keyboard = nil
    }

    private static let margin: CGFloat = 8

    private func place() {
        guard let view, let host, let window = view.window, line < view.page.document.lines.count else { return }
        view.layout.ensureLayout(for: view.textContainer)
        var block = view.layout.rect(ofLine: line)
        block.origin.x = view.page.line(line).edge
        let place = view.convert(block, to: window)
        let area = window.bounds.inset(by: window.safeAreaInsets).insetBy(dx: Self.margin, dy: Self.margin)
        let bottom = min(area.maxY, (view.bar.top ?? keyboardTop ?? .infinity) - Self.margin / 2)
        // A line that is scrolled out of sight keeps it at the edge.
        let start = min(max(place.minY, area.minY), bottom)
        let end = min(max(place.maxY, area.minY), bottom)
        let (above, below) = (start - Self.margin / 2 - area.minY, bottom - end - Self.margin / 2)
        let isBelow = below >= min(size.height, BlockMenuView.rowHeight * 4) || below >= above
        let height = min(size.height, max(isBelow ? below : above, BlockMenuView.rowHeight))
        let width = min(size.width, area.width)
        host.view.frame = CGRect(
            x: max(area.minX, min(place.minX - Self.margin, area.maxX - width)),
            y: isBelow ? min(end + Self.margin / 2, bottom - height) : max(area.minY, start - Self.margin / 2 - height),
            width: width, height: height)
    }

    /// Where the keyboard begins, once it moved.
    private var keyboardTop: CGFloat?

    private func follow() {
        scrolling = view?.scrollingPage?.observe(\.contentOffset) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.place() }
        }
        keyboard = NotificationCenter.default.addObserver(
            forName: UIResponder.keyboardWillChangeFrameNotification, object: nil, queue: .main
        ) { [weak self] note in
            let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
            MainActor.assumeIsolated {
                guard let self, let frame, let window = self.view?.window else { return }
                self.keyboardTop = window.convert(frame, from: nil).minY
                self.place()
            }
        }
    }
}
#endif
