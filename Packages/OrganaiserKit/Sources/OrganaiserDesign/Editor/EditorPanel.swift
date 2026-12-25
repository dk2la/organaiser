#if canImport(AppKit)
import AppKit
import OrganaiserCore
import SwiftUI

/// Shows the menu of blocks, or the field for the address of a link, below the line it is about: over everything else
/// in the window, so that no scrolling page or dialog cuts it off. The menu never takes the keyboard from the text.
@MainActor
final class EditorPanel {
    private weak var view: NoteTextView?
    private var host: Host?
    /// The line it is below.
    private var line = 0
    private var observer: (any NSObjectProtocol)?

    init(view: NoteTextView) { self.view = view }

    func show(_ content: some View, line index: Int) {
        guard let window = view?.window?.contentView else { return }
        let content = AnyView(content.padding(Host.margin))
        if let host { host.rootView = content } else {
            let host = Host(rootView: content)
            host.sizingOptions = [.intrinsicContentSize]
            host.wantsLayer = true
            host.layer?.zPosition = 100
            window.addSubview(host, positioned: .above, relativeTo: nil)
            self.host = host
            followScrolling()
        }
        line = index
        place()
    }

    func close() {
        host?.removeFromSuperview()
        host = nil
        observer.map(NotificationCenter.default.removeObserver)
        observer = nil
    }

    /// `slash()`: at the left of the block and 4 points below it, but never out of the window.
    func place() {
        guard let view, let host, let window = host.superview, line < view.page.document.lines.count else { return }
        let size = host.fittingSize
        let content = NSSize(width: size.width - 2 * Host.margin, height: size.height - 2 * Host.margin)
        var block = view.layout.rect(ofLine: line)
        block.origin.x = EditorLine(line, in: view.page.document).edge
        let place = window.convert(block, from: view)
        let left = max(0, min(place.minX, window.bounds.width - content.width - 10))
        // From the top of the window.
        let below = window.isFlipped ? place.maxY : window.bounds.height - place.minY
        let top = EditorLayoutManager.onPixel(max(0, min(below + 4, window.bounds.height - content.height - 10)))
        host.frame = NSRect(
            x: left - Host.margin,
            y: window.isFlipped ? top - Host.margin : window.bounds.height - top - content.height - Host.margin,
            width: size.width, height: size.height)
    }

    private func followScrolling() {
        guard let page = view?.enclosingScrollView?.contentView else { return }
        page.postsBoundsChangedNotifications = true
        observer = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: page, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.place() } }
    }

    private final class Host: NSHostingView<AnyView> {
        /// Around the panel, for its shadow.
        static let margin: CGFloat = 60

        override var acceptsFirstResponder: Bool { false }

        /// Clicks on the shadow are for what is below it.
        override func hitTest(_ point: NSPoint) -> NSView? {
            frame.insetBy(dx: Self.margin, dy: Self.margin).contains(point) ? super.hitTest(point) : nil
        }
    }
}

/// `#slash`: what a block can become, and what to type for it.
struct BlockMenuView: View {
    let menu: BlockMenu
    let choose: (BlockMenu.Entry) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(menu.hits.enumerated()), id: \.element.id) { index, entry in
                Row(entry: entry, isOn: index == menu.index) { choose(entry) }
            }
        }
        .padding(6)
        .frame(width: 230)
        .popSurface(radius: 9)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Blocks")
    }

    private struct Row: View {
        let entry: BlockMenu.Entry
        let isOn: Bool
        let action: () -> Void
        @State private var isHovered = false

        var body: some View {
            Button(action: action) {
                HStack(spacing: 10) {
                    Text(entry.name)
                        .font(TextRole.body.font)
                        .foregroundStyle(ColorRole.text.color)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(entry.mark)
                        .font(TextRole.callout.font)
                        .foregroundStyle(ColorRole.textSecondary.color)
                        .accessibilityHidden(true)
                }
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .contentShape(Rectangle())
                .rowSurface(isOn: isOn, isHovered: isHovered)
            }
            .buttonStyle(.plain)
            .focusable(false)
            .onHover { isHovered = $0 }
            .accessibilityAddTraits(isOn ? .isSelected : [])
        }
    }
}

/// Asks for the address of a link, in the look of the menu of blocks. An empty one takes the link away.
struct LinkField: View {
    @State private var address: String
    private let isLink: Bool
    private let open: () -> Void
    private let finish: (String?) -> Void
    private let leave: () -> Void
    @FocusState private var isFocused: Bool

    /// - Parameters:
    ///   - address: the one that is there.
    ///   - finish: Return was pressed, or Escape (nil).
    ///   - leave: the user went on somewhere else.
    init(
        address: String?, open: @escaping () -> Void, finish: @escaping (String?) -> Void,
        leave: @escaping () -> Void
    ) {
        _address = State(initialValue: address ?? "")
        isLink = address != nil
        (self.open, self.finish, self.leave) = (open, finish, leave)
    }

    var body: some View {
        HStack(spacing: 8) {
            TextField("Address", text: $address, prompt: Text("Paste or type a link"))
                .textFieldStyle(.plain)
                .font(TextRole.body.font)
                .foregroundStyle(ColorRole.text.color)
                .focused($isFocused)
                .onSubmit { finish(address) }
                .onKeyPress(.escape) {
                    finish(nil)
                    return .handled
                }
            if isLink { IconButton("Open Link", systemImage: "arrow.up.right", action: open) }
            KeyCap("↩").accessibilityHidden(true)
        }
        .padding(.horizontal, 12)
        .frame(width: 360, height: 42)
        .popSurface(radius: 9)
        .onAppear { isFocused = true }
        .onChange(of: isFocused) { if !isFocused { leave() } }
    }
}
#endif
