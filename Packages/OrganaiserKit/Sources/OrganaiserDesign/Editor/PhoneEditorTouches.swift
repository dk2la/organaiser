#if canImport(UIKit)
import OrganaiserCore
import UIKit

/// A tap on a checkbox ticks it, and a tap on a link opens it while nobody is writing. Neither moves the cursor nor
/// opens the keyboard; every other tap is the text view's own.
@MainActor
final class EditorTouches: NSObject, UIGestureRecognizerDelegate {
    private unowned let view: NoteTextView
    private lazy var tap = UITapGestureRecognizer(target: self, action: #selector(tapped))

    enum Target: Hashable {
        case checkbox(Int)
        case link(URL)
    }

    init(view: NoteTextView) { self.view = view }

    func install() {
        tap.delegate = self
        view.addGestureRecognizer(tap)
    }

    /// The smallest thing that a finger hits well.
    private static let targetSize: CGFloat = 44

    func target(at point: CGPoint) -> Target? {
        if let index = checkbox(at: point) { return .checkbox(index) }
        // While writing the finger puts the cursor into the link, which the button above the keyboard then changes.
        return view.isWriting ? nil : link(at: point).map(Target.link)
    }

    /// The checkbox that is nearest to a point, up to half a finger away, but not over the text beside it.
    func checkbox(at point: CGPoint) -> Int? {
        guard view.textStorage.length > 0 else { return nil }
        let (document, half) = (view.page.document, Self.targetSize / 2)
        let glyph = view.layout.glyphIndex(for: point, in: view.textContainer)
        let index = document.line(at: view.layout.characterIndexForGlyph(at: glyph))
        var nearest: (index: Int, distance: CGFloat)?
        for index in max(0, index - 1)...min(document.lines.count - 1, index + 1)
        where document.lines[index].kind.isCheckbox {
            let (line, box) = (view.page.line(index), view.drawing.checkbox(of: index))
            let left = min(box.midX - half, line.indent - Self.targetSize)
            let distance = abs(point.y - box.midY)
            guard (left..<line.indent).contains(point.x), distance <= max(half, box.height / 2),
                  distance < nearest?.distance ?? .infinity else { continue }
            nearest = (index, distance)
        }
        return nearest?.index
    }

    private func link(at point: CGPoint) -> URL? {
        guard view.textStorage.length > 0 else { return nil }
        let (layout, container) = (view.layout, view.textContainer)
        let glyph = layout.glyphIndex(for: point, in: container)
        let letter = layout.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
        // Behind the end of a line the nearest letter is far away.
        guard letter.insetBy(dx: -4, dy: 0).contains(point) else { return nil }
        let place = layout.characterIndexForGlyph(at: glyph)
        return view.page.document.link(at: place..<place).flatMap { URL(string: $0.address) }
    }

    @objc private func tapped() {
        switch target(at: tap.location(in: view)) {
        case .checkbox(let index)?:
            view.tick(index)
            UISelectionFeedbackGenerator().selectionChanged()
        case .link(let url)?: view.openLink(url)
        case nil: break
        }
    }

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        target(at: touch.location(in: view)) != nil
    }

    /// The text view would put the cursor there. Scrolling and selecting a word go on.
    func gestureRecognizer(
        _ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool {
        other.view?.isDescendant(of: view) == true && !(other is UIPanGestureRecognizer)
            && !(other is UILongPressGestureRecognizer)
    }
}
#endif
