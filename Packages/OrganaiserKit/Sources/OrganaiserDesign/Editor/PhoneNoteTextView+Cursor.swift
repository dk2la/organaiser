#if canImport(UIKit)
import OrganaiserCore
import UIKit

/// The cursor of the iPhone: where it can be, how high it is, and that it stays on the screen.
extension NoteTextView {
    /// Follows the cursor to where a finger or a key puts it, and out of marks, which nobody sees.
    func textViewDidChangeSelection(_ textView: UITextView) {
        defer {
            styleTyping()
            placePrompts()
        }
        guard knownChanges == 0, markedTextRange == nil else { return }
        let (old, new) = (page.editor.selection, selectedPlaces)
        if !page.document.showsAnything(in: new), new.upperBound <= page.document.units.count {
            let seen = isTextNew ? new : moved(from: old, to: new)
            if seen != new { selectAsItIs(NSRange(seen)) }
        }
        page.editor.select(selectedPlaces)
        history.cursorMoved(to: selectedPlaces)
        updateMenu()
    }

    /// The place that a cursor between marks stands for. A key or the trackpad of the keyboard goes on over marks until
    /// something changes on the screen; a finger points at the place itself.
    private func moved(from old: Range<Int>, to new: Range<Int>) -> Range<Int> {
        let document = page.document
        let isStep = CACurrentMediaTime() - lastTouch > 1 && old.isEmpty && new != old
            && (new.isEmpty || new.lowerBound == old.lowerBound || new.upperBound == old.lowerBound)
            && old.upperBound <= document.units.count && document.stop(near: old.lowerBound) == old.lowerBound
            && !document.showsAnything(in: min(old.lowerBound, new.lowerBound)..<max(old.upperBound, new.upperBound))
        guard isStep else {
            let stop = document.stop(near: new.lowerBound)
            return stop..<stop
        }
        func next(to place: Int) -> Int {
            new.lowerBound < old.lowerBound ? document.place(before: place) : document.place(after: place)
        }
        var place = next(to: old.lowerBound)
        guard !new.isEmpty else { return place..<place }
        // With Shift something has to be selected that can be seen.
        while !document.showsAnything(in: min(place, old.lowerBound)..<max(place, old.lowerBound)) {
            guard next(to: place) != place else { break }
            place = next(to: place)
        }
        return min(place, old.lowerBound)..<max(place, old.lowerBound)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let view = super.hitTest(point, with: event)
        if view != nil, event?.type == .touches { lastTouch = CACurrentMediaTime() }
        return view
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        super.point(inside: point, with: event) || touches.checkbox(at: point) != nil
    }

    func styleTyping() {
        guard selectedRange.length == 0, markedTextRange == nil,
              selectedRange.location <= page.document.units.count else { return }
        typingAttributes = styling.attributes(ofLine: page.document.line(at: selectedRange.location))
    }

    /// The system makes the cursor as high as the row with the space around it. Here it is as high as the letters.
    override func caretRect(for position: UITextPosition) -> CGRect {
        let caret = super.caretRect(for: position)
        let place = offset(from: beginningOfDocument, to: position)
        guard place <= page.document.units.count, let row = row(at: place, near: caret.midY) else { return caret }
        let (top, height) = layout.cursor(inRow: row, ofLine: page.document.line(at: place))
        return CGRect(x: caret.minX, y: top, width: caret.width, height: height)
    }

    /// The row that a cursor stands in. Where a line is broken it can be the end of one or the start of the next.
    private func row(at place: Int, near middle: CGFloat) -> CGRect? {
        let (length, extra) = (textStorage.length, layout.extraLineFragmentRect)
        if place == length, extra.height > 0 { return extra }
        guard length > 0 else { return nil }
        let rows = [place, place - 1].filter { (0..<length).contains($0) }.map {
            layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: $0), effectiveRange: nil)
        }
        return rows.first { ($0.minY..<$0.maxY).contains(middle) } ?? rows.first
    }

    /// The page around the text scrolls, and only the text knows where the cursor is.
    func showCursor() {
        guard isFirstResponder else { return }
        cursorShownAt = CACurrentMediaTime()
        scrollToCursor()
    }

    /// The page grows a moment after the text did; until then it cannot scroll to where the cursor is.
    func heightChanged() {
        if CACurrentMediaTime() - cursorShownAt < 0.5 { scrollToCursor() }
    }

    private func scrollToCursor() {
        DispatchQueue.main.async { [weak self] in
            guard let self, isFirstResponder, let end = selectedTextRange?.end, let page = scrollingPage else { return }
            let cursor = caretRect(for: end).insetBy(dx: 0, dy: -Spacing.xLarge)
            page.scrollRectToVisible(convert(cursor, to: page), animated: false)
        }
    }

    var scrollingPage: UIScrollView? {
        var ancestor = superview
        while let view = ancestor, !(view is UIScrollView) { ancestor = view.superview }
        return ancestor as? UIScrollView
    }
}
#endif
