#if canImport(UIKit)
import OrganaiserCore
import SwiftUI

/// The bar above the keyboard of the iPhone: what the Mac has keys for. It shows what the text at the cursor is.
@MainActor
final class EditorBar {
    @MainActor @Observable
    final class Model {
        fileprivate(set) var state = MarkdownEditor.State()
        fileprivate(set) var isMenuOpen = false
        fileprivate(set) var isAskingForLink = false
    }

    private unowned let textView: NoteTextView
    private let model = Model()

    init(view: NoteTextView) { textView = view }

    lazy var view: UIView = Holder(EditorBarView(model: model) { [weak self] in self?.press($0) })

    func show(_ editor: MarkdownEditor) {
        // Views that show the same are not made again.
        if model.state != editor.state { model.state = editor.state }
        if model.isMenuOpen != (editor.menu != nil) { model.isMenuOpen = editor.menu != nil }
        if model.isAskingForLink != textView.isAskingForLink { model.isAskingForLink = textView.isAskingForLink }
    }

    /// In the window of the text: where the bar begins, above the keyboard. nil while it is not on the screen.
    var top: CGFloat? {
        guard let window = view.window, let own = textView.window else { return nil }
        return own.convert(window.convert(view.convert(CGPoint.zero, to: nil), to: nil), from: nil).y
    }

    private func press(_ button: EditorBarView.Item) {
        switch button {
        case .blocks: textView.toggleBlocks()
        case .key(let key): textView.press(key)
        case .link: textView.askForLink()
        case .hideKeyboard: textView.resignFirstResponder()
        }
    }

    /// As high as the bar with the space around it, and as wide as the keyboard.
    private final class Holder: UIView {
        private let content: UIView & UIContentView

        init(_ bar: EditorBarView) {
            content = UIHostingConfiguration { bar }.margins(.all, 0).makeContentView()
            super.init(frame: CGRect(x: 0, y: 0, width: 320, height: EditorBarView.height))
            autoresizingMask = .flexibleWidth
            content.backgroundColor = .clear
            addSubview(content)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("Made in code only") }

        override var intrinsicContentSize: CGSize {
            CGSize(width: UIView.noIntrinsicMetric, height: EditorBarView.height)
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            content.frame = bounds
        }
    }
}

struct EditorBarView: View {
    enum Item: Hashable {
        case blocks
        case key(EditorKey)
        case link
        case hideKeyboard
    }

    /// With the space around the bar.
    static let height: CGFloat = 60

    let model: EditorBar.Model
    let press: (Item) -> Void

    private var state: MarkdownEditor.State { model.state }
    private static let checkbox = BlockMenu.entries.first { $0.name == "Checkbox" }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            bar(namesBlock: true)
            bar(namesBlock: false)
        }
        .padding(.horizontal, 6)
        .frame(height: 48)
        .popSurface(radius: 14)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        // The keyboard does not grow with the text either. Holding a button shows it large.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Format")
    }

    private func bar(namesBlock: Bool) -> some View {
        HStack(spacing: 0) {
            blocks(isNamed: namesBlock)
            if let checkbox = Self.checkbox {
                item("Checkbox", "checklist", .key(.block(checkbox)), isOn: state.block == checkbox)
                    .disabled(state.block == nil)
            }
            item("Bold", "bold", .key(.bold), isOn: state.isBold).disabled(!state.canFormat)
            item("Italic", "italic", .key(.italic), isOn: state.isItalic).disabled(!state.canFormat)
            item(state.isLink ? "Edit Link" : "Add Link", "link", .link, isOn: state.isLink || model.isAskingForLink)
                .disabled(!state.canFormat)
            if state.block?.isListItem == true {
                item("Move Out", "decrease.indent", .key(.backTab))
                item("Move In", "increase.indent", .key(.tab))
            }
            Spacer(minLength: 0)
            item("Hide Keyboard", "keyboard.chevron.compact.down", .hideKeyboard)
        }
    }

    private func blocks(isNamed: Bool) -> some View {
        let name = state.block?.name ?? "Title"
        return Button { press(.blocks) } label: {
            HStack(spacing: 6) {
                if isNamed {
                    Text(name).font(TextRole.subheadline.font.weight(.medium)).lineLimit(1).fixedSize()
                } else {
                    Image(systemName: Self.symbol(of: state.block))
                }
                Image(systemName: "chevron.down").font(TextRole.caption2.font.weight(.semibold))
                    .foregroundStyle(ColorRole.textSecondary.color)
                    .rotationEffect(.degrees(model.isMenuOpen ? 180 : 0))
            }
            .padding(.horizontal, 10)
        }
        .buttonStyle(ItemStyle(isOn: model.isMenuOpen))
        .disabled(state.block == nil)
        .accessibilityLabel("Block")
        .accessibilityValue(name)
        .accessibilityHint("Changes what the block is")
        .accessibilityShowsLargeContentViewer { Label(name, systemImage: Self.symbol(of: state.block)) }
    }

    private func item(_ title: String, _ symbol: String, _ item: Item, isOn: Bool = false) -> some View {
        Button { press(item) } label: { Image(systemName: symbol).frame(minWidth: 34, maxWidth: 44) }
            .buttonStyle(ItemStyle(isOn: isOn))
            .accessibilityLabel(title)
            .accessibilityAddTraits(isOn ? .isSelected : [])
            .accessibilityShowsLargeContentViewer { Label(title, systemImage: symbol) }
    }

    static func symbol(of block: BlockMenu.Entry?) -> String {
        switch block?.name {
        case "Heading": "textformat.size.larger"
        case "Subheading": "textformat.size.smaller"
        case "Bullet list": "list.bullet"
        case "Numbered list": "list.number"
        case "Checkbox": "checklist"
        case "Quote": "text.quote"
        case "Code": "chevron.left.forwardslash.chevron.right"
        default: "text.alignleft"
        }
    }

    /// 44 points high for the finger, with a smaller surface when it is on.
    private struct ItemStyle: ButtonStyle {
        let isOn: Bool
        @Environment(\.isEnabled) private var isEnabled

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(TextRole.body.font)
                .foregroundStyle((isEnabled ? ColorRole.text : .textQuaternary).color)
                .frame(height: 36)
                .rowSurface(isOn: isOn || configuration.isPressed, radius: 8)
                .frame(height: 44)
                .contentShape(Rectangle())
        }
    }
}
#endif
