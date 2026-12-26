import OrganaiserCore
import SwiftUI

/// `#slash`: what a block can become, and what to type for it. On the iPhone its rows are as high as a finger needs
/// them, and it scrolls where the keyboard leaves too little room.
struct BlockMenuView: View {
    let menu: BlockMenu
    let choose: (BlockMenu.Entry) -> Void

    #if canImport(AppKit)
    static let rowHeight: CGFloat = 30
    private static let width: CGFloat = 230
    #else
    static var rowHeight: CGFloat { max(44, UIFont.preferredFont(forTextStyle: .body).lineHeight + 22) }
    private static var width: CGFloat { UIFontMetrics(forTextStyle: .body).scaledValue(for: 250) }
    #endif
    private static let padding: CGFloat = 6

    var size: CGSize {
        CGSize(width: Self.width, height: CGFloat(menu.hits.count) * Self.rowHeight + 2 * Self.padding)
    }

    var body: some View {
        #if canImport(AppKit)
        rows
            .frame(width: size.width, height: size.height)
            .modifier(Surface())
        #else
        ScrollViewReader { scroll in
            ScrollView { rows }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicatorsFlash(onAppear: true)
                .onAppear { scroll.scrollTo(menu.hits[menu.index].id) }
                .onChange(of: menu) { scroll.scrollTo(menu.hits[menu.index].id) }
        }
        .modifier(Surface())
        #endif
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(Array(menu.hits.enumerated()), id: \.element.id) { index, entry in
                Row(entry: entry, isOn: index == menu.index) { choose(entry) }
            }
        }
        .padding(Self.padding)
    }

    private struct Surface: ViewModifier {
        func body(content: Content) -> some View {
            content
                .popSurface(radius: 9)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Blocks")
        }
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
                        .offset(y: -0.5)  // Where a browser puts it.
                        .foregroundStyle(ColorRole.text.color)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(entry.mark)
                        .font(TextRole.callout.font)
                        .foregroundStyle(ColorRole.textSecondary.color)
                        .accessibilityHidden(true)
                }
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(height: BlockMenuView.rowHeight)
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
    #if canImport(AppKit)
    static let size = CGSize(width: 360, height: 42)
    #else
    static var size: CGSize { CGSize(width: 480, height: BlockMenuView.rowHeight + 8) }
    #endif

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
                #if os(iOS)
                .keyboardType(.URL)
                .textContentType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .accessibilityLabel("Address")
                #endif
            #if canImport(AppKit)
            if isLink { IconButton("Open Link", systemImage: "arrow.up.right", action: open) }
            KeyCap("↩").accessibilityHidden(true)
            #else
            if isLink { button("Open Link", "arrow.up.right", action: open) }
            button("Cancel", "xmark") { finish(nil) }
            #endif
        }
        .padding(.leading, 12)
        .padding(.trailing, Self.trailingPadding)
        #if canImport(AppKit)
        .frame(width: Self.size.width, height: Self.size.height)
        #else
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        #endif
        .popSurface(radius: 9)
        .onAppear { isFocused = true }
        .onChange(of: isFocused) { if !isFocused { leave() } }
    }

    #if canImport(AppKit)
    private static let trailingPadding: CGFloat = 12
    #else
    private static let trailingPadding: CGFloat = 4

    /// As large as a finger needs it.
    private func button(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            AppIcon(symbol)
                .foregroundStyle(ColorRole.textSecondary.color)
                .frame(width: 40, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
    #endif
}
