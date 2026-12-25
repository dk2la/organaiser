#if canImport(AppKit)
import AppKit
import OrganaiserCore

/// Moving the cursor and selecting. The marks are there for the text view, so it stops at places that look the same;
/// here it goes on until something changes on the screen.
extension NoteTextView {
    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        let isExact = knownChanges > 0 || isMoving || stillSelecting || hasMarkedText()
            || undo.isUndoing || undo.isRedoing || ranges.count != 1
        super.setSelectedRanges(
            isExact ? ranges : [NSValue(range: visible(ranges[0].rangeValue))], affinity: affinity,
            stillSelecting: stillSelecting)
        guard !isMoving, let range = Range(selectedRange()) else { return }
        page.editor.select(range)
        if knownChanges == 0 { updateMenu() }
    }

    /// A cursor between marks goes to the place that they stand for, and so does a selection of nothing but marks.
    private func visible(_ range: NSRange) -> NSRange {
        let document = page.document
        guard NSMaxRange(range) <= document.units.count, let places = Range(range) else { return range }
        guard !document.showsAnything(in: places) else { return range }
        return NSRange(location: document.stop(near: places.lowerBound), length: 0)
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        redraw()  // The placeholder goes with the cursor.
        guard selectedRange().length == 0, !hasMarkedText() else { return }
        typingAttributes = styling.attributes(ofLine: page.document.line(at: selectedRange().location))
    }

    /// Repeats a movement until it is seen.
    private func move(_ step: () -> Void) {
        let start = selectedRange()
        let document = page.document
        isMoving = true
        while true {
            let before = selectedRange()
            step()
            let now = selectedRange()
            guard now != before, isUnseen(from: start, to: now, in: document) else { break }
        }
        isMoving = false
        setSelectedRange(selectedRange(), affinity: selectionAffinity, stillSelecting: false)
    }

    private func isUnseen(from start: NSRange, to now: NSRange, in document: MarkdownDocument) -> Bool {
        if start.length == 0, now.length == 0 {
            // The backticks around code are lines of their own for the text view.
            return document.isSamePlace(start.location, now.location)
                || !document.isReachable(document.line(at: now.location))
        }
        let ends = [(start.location, now.location), (NSMaxRange(start), NSMaxRange(now))]
        return !ends.contains { document.showsAnything(in: min($0, $1)..<max($0, $1)) }
    }

    override func moveLeft(_ sender: Any?) { move { super.moveLeft(sender) } }
    override func moveRight(_ sender: Any?) { move { super.moveRight(sender) } }
    override func moveBackward(_ sender: Any?) { move { super.moveBackward(sender) } }
    override func moveForward(_ sender: Any?) { move { super.moveForward(sender) } }
    override func moveWordLeft(_ sender: Any?) { move { super.moveWordLeft(sender) } }
    override func moveWordRight(_ sender: Any?) { move { super.moveWordRight(sender) } }
    override func moveWordBackward(_ sender: Any?) { move { super.moveWordBackward(sender) } }
    override func moveWordForward(_ sender: Any?) { move { super.moveWordForward(sender) } }

    override func moveUp(_ sender: Any?) {
        if !moveInMenu(by: -1) { move { super.moveUp(sender) } }
    }

    override func moveDown(_ sender: Any?) {
        if !moveInMenu(by: 1) { move { super.moveDown(sender) } }
    }

    override func moveLeftAndModifySelection(_ sender: Any?) { move { super.moveLeftAndModifySelection(sender) } }
    override func moveRightAndModifySelection(_ sender: Any?) { move { super.moveRightAndModifySelection(sender) } }
    override func moveBackwardAndModifySelection(_ sender: Any?) {
        move { super.moveBackwardAndModifySelection(sender) }
    }
    override func moveForwardAndModifySelection(_ sender: Any?) {
        move { super.moveForwardAndModifySelection(sender) }
    }
    override func moveWordLeftAndModifySelection(_ sender: Any?) {
        move { super.moveWordLeftAndModifySelection(sender) }
    }
    override func moveWordRightAndModifySelection(_ sender: Any?) {
        move { super.moveWordRightAndModifySelection(sender) }
    }
    override func moveWordBackwardAndModifySelection(_ sender: Any?) {
        move { super.moveWordBackwardAndModifySelection(sender) }
    }
    override func moveWordForwardAndModifySelection(_ sender: Any?) {
        move { super.moveWordForwardAndModifySelection(sender) }
    }
    override func moveUpAndModifySelection(_ sender: Any?) { move { super.moveUpAndModifySelection(sender) } }
    override func moveDownAndModifySelection(_ sender: Any?) { move { super.moveDownAndModifySelection(sender) } }

    // MARK: The mouse

    /// The checkbox at a point; `.b.todo` takes a click in the space before its text.
    func checkbox(at point: NSPoint) -> Int? {
        guard let textContainer else { return nil }
        let glyph = layout.glyphIndex(for: point, in: textContainer)
        let index = page.document.line(at: layout.characterIndexForGlyph(at: glyph))
        guard page.document.lines[index].kind.isCheckbox, layout.rect(ofLine: index).contains(point) else { return nil }
        let edge = EditorLine(index, in: page.document).edge
        return (edge..<(edge + 22)).contains(point.x) ? index : nil
    }

    override func mouseDown(with event: NSEvent) {
        guard let index = checkbox(at: convert(event.locationInWindow, from: nil)) else {
            return super.mouseDown(with: event)
        }
        tick(index)
    }

    /// Ticks a checkbox without putting the cursor there, and saves that when nobody is writing.
    func tick(_ index: Int) {
        guard let range = Range(selectedRange()),
              let edit = page.document.ticking(line: index, keeping: range) else { return }
        make(edit)
        if window?.firstResponder !== self { actions?.end() }
    }

    override func mouseMoved(with event: NSEvent) {
        if checkbox(at: convert(event.locationInWindow, from: nil)) == nil { super.mouseMoved(with: event) } else {
            NSCursor.arrow.set()
        }
    }

    func textView(_ view: NSTextView, clickedOnLink link: Any, at place: Int) -> Bool {
        guard let url = link as? URL, let scheme = url.scheme?.lowercased() else { return true }
        // An address in a text from somewhere else must not start a program or open a file.
        if ["http", "https", "mailto", "tel"].contains(scheme) { NSWorkspace.shared.open(url) }
        return true
    }
}
#endif
