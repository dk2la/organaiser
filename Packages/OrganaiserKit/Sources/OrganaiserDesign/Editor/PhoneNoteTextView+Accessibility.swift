#if canImport(UIKit)
import OrganaiserCore
import UIKit

/// VoiceOver reads a text block by block: "Checkbox, not done, Losing the cursor". A double tap ticks a checkbox, or
/// starts writing in any other block. While the user writes, the whole text is one element, as in every text field.
extension NoteTextView {
    private var isReadAsBlocks: Bool { !isFirstResponder && textStorage.length > 0 }

    override var isAccessibilityElement: Bool {
        get { !isReadAsBlocks }
        set {}
    }

    override var accessibilityElements: [Any]? {
        get { isReadAsBlocks ? blocks : nil }
        set {}
    }

    override var accessibilityValue: String? {
        get { textStorage.length > 0 ? spoken.string : kind.placeholder }
        set {}
    }

    override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
        get {
            guard isFirstResponder, let (name, index) = spokenTick else { return nil }
            return [UIAccessibilityCustomAction(name: name) { [weak self] _ in
                self?.tick(index)
                return true
            }]
        }
        set {}
    }

    private var blocks: [EditorBlockElement] {
        if let spokenBlocks { return spokenBlocks }
        layout.ensureLayout(for: textContainer)
        let new = SpokenText.blocks(of: page.document).map { EditorBlockElement($0, in: self) }
        spokenBlocks = new
        return new
    }

    /// A tick that VoiceOver made changes what the block is called.
    func textIsSettled() {
        guard !isFirstResponder, UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .layoutChanged, argument: nil)
    }

    /// Puts the cursor behind the text of a line.
    func write(inLine index: Int) {
        guard becomeFirstResponder(), index < page.document.lines.count else { return }
        selectedRange = NSRange(location: page.document.lines[index].end, length: 0)
    }
}

/// One block for VoiceOver.
final class EditorBlockElement: UIAccessibilityElement {
    private weak var view: NoteTextView?
    private let block: SpokenText.Block

    init(_ block: SpokenText.Block, in view: NoteTextView) {
        (self.block, self.view) = (block, view)
        super.init(accessibilityContainer: view)
        accessibilityLabel = block.text
        accessibilityFrameInContainerSpace = block.lines.reduce(view.layout.rect(ofLine: block.lines.lowerBound)) {
            $0.union(view.layout.rect(ofLine: $1))
        }
        var actions: [UIAccessibilityCustomAction] = []
        switch block.kind {
        case .title, .heading: accessibilityTraits = .header
        case .checkbox(let isDone):
            accessibilityTraits = .button
            accessibilityHint = NoteTextView.tickName(isDone: isDone)
            actions.append(UIAccessibilityCustomAction(name: "Edit") { [weak self] _ in
                self?.write()
                return true
            })
        default: accessibilityTraits = .staticText
        }
        for link in block.links {
            guard let url = URL(string: link.address) else { continue }
            actions.append(UIAccessibilityCustomAction(name: "Open \(link.name)") { [weak self] _ in
                self?.view?.openLink(url)
                return true
            })
        }
        accessibilityCustomActions = actions
    }

    private func write() { view?.write(inLine: block.lines.upperBound) }

    override func accessibilityActivate() -> Bool {
        if case .checkbox = block.kind { view?.tick(block.lines.lowerBound) } else { write() }
        return true
    }
}
#endif
