#if canImport(AppKit)
import AppKit
import OrganaiserCore

/// Changing the text: every way to do it goes through the editor.
extension NoteTextView {
    /// Does what the editor says about a key.
    /// - Parameter native: what the text view does for it by itself. It is used where the result is the same, because
    ///   then a word that was typed is undone at once.
    /// - Returns: whether the key did something.
    @discardableResult
    func press(_ key: EditorKey, native: (() -> Void)? = nil) -> Bool {
        page.editor.select(Range(selectedRange()) ?? 0..<0)
        guard let edit = page.editor.edit(for: key) else { return false }
        make(edit, native: edit.isPlain ? native : nil)
        return true
    }

    func make(_ edit: TextEdit, native: (() -> Void)? = nil) {
        if let native {
            knownChanges += 1
            native()
            knownChanges -= 1
        } else if !edit.range.isEmpty || !edit.text.isEmpty {
            breakUndoCoalescing()
            rememberSelection()
            replace(NSRange(edit.range), with: edit.text)
        }
        selectAsItIs(NSRange(edit.selection))
        if native == nil { rememberSelection() }
        page.editor.select(edit.selection)
        page.editor.finish(edit)
        updateMenu()
        scrollRangeToVisible(selectedRange())
    }

    private func replace(_ range: NSRange, with text: String) {
        knownChanges += 1
        defer { knownChanges -= 1 }
        guard shouldChangeText(in: range, replacementString: text) else { return }
        textStorage?.replaceCharacters(in: range, with: text)
        didChangeText()
        breakUndoCoalescing()
    }

    func selectAsItIs(_ range: NSRange) {
        knownChanges += 1
        setSelectedRange(range)
        knownChanges -= 1
    }

    /// Undoing a change of the marks, such as a tick, leaves the cursor where it was.
    private func rememberSelection() {
        let range = selectedRange()
        undo.registerUndo(withTarget: self) { view in
            MainActor.assumeIsolated {
                if NSMaxRange(range) <= view.textStorage?.length ?? 0 { view.selectAsItIs(range) }
                view.rememberSelection()
            }
        }
    }

    /// The system changes the text also without a key, to correct a word for example. What the editor would do
    /// differently, it does here.
    override func shouldChangeText(inRanges ranges: [NSValue], replacementStrings: [String]?) -> Bool {
        let isUndoing = undo.isUndoing || undo.isRedoing
        if knownChanges == 0, !isUndoing, !hasMarkedText(), ranges.count == 1, let text = replacementStrings?.first,
           let range = Range(ranges[0].rangeValue), let edit = page.editor.edit(replacing: range, with: text),
           edit.range != range || edit.text != text {
            make(edit)
            return false
        }
        return super.shouldChangeText(inRanges: ranges, replacementStrings: replacementStrings)
    }

    func textDidChange(_ notification: Notification) {
        if knownChanges == 0, !hasMarkedText() {
            page.editor.select(Range(selectedRange()) ?? 0..<0)
            page.editor.finish()
            updateMenu()
        }
        textChanged()
        actions?.type(string)
    }

    func textChanged() {
        spokenText = nil
        invalidateIntrinsicContentSize()
        redraw()
    }

    // MARK: Typing

    override func insertText(_ string: Any, replacementRange: NSRange) {
        let text = (string as? NSAttributedString)?.string ?? string as? String ?? ""
        let native = { super.insertText(string, replacementRange: replacementRange) }
        guard !hasMarkedText() else { return native() }
        if replacementRange.location == NSNotFound || replacementRange == selectedRange() {
            // Dictation says "new line" with a line break.
            press(text.isEmpty ? .clear : text == "\n" ? .return : .text(text), native: native)
        } else if let range = Range(replacementRange), let edit = page.editor.edit(replacing: range, with: text) {
            make(edit)
        }
    }

    /// An input method puts a word together. Marks that are selected have to go first.
    override func setMarkedText(_ string: Any, selectedRange selected: NSRange, replacementRange: NSRange) {
        if !hasMarkedText(), selectedRange().length > 0, replacementRange.location == NSNotFound { press(.clear) }
        super.setMarkedText(string, selectedRange: selected, replacementRange: replacementRange)
    }

    override func insertNewline(_ sender: Any?) {
        guard NSApp?.currentEvent?.modifierFlags.contains(.shift) != true else { return insertLineBreak(sender) }
        press(.return) { super.insertNewline(sender) }
    }

    override func insertLineBreak(_ sender: Any?) { press(.lineBreak) }

    override func insertNewlineIgnoringFieldEditor(_ sender: Any?) { press(.lineBreak) }

    /// Tab moves an item of a list further in; elsewhere it goes on to the next field.
    override func insertTab(_ sender: Any?) {
        if !press(.tab) { window?.selectNextKeyView(sender) }
    }

    func usesTab(back: Bool) -> Bool {
        page.editor.select(Range(selectedRange()) ?? 0..<0)
        return page.editor.edit(for: back ? .backTab : .tab) != nil
    }

    override func insertBacktab(_ sender: Any?) {
        if !press(.backTab) { window?.selectPreviousKeyView(sender) }
    }

    // MARK: Deleting

    override func deleteBackward(_ sender: Any?) { press(.backspace) { super.deleteBackward(sender) } }

    override func deleteForward(_ sender: Any?) { press(.forwardDelete) { super.deleteForward(sender) } }

    override func delete(_ sender: Any?) { press(.clear) { super.delete(sender) } }

    override func deleteWordBackward(_ sender: Any?) {
        delete(.backspace) { moveWordBackwardAndModifySelection(sender) }
    }

    override func deleteWordForward(_ sender: Any?) {
        delete(.forwardDelete) { moveWordForwardAndModifySelection(sender) }
    }

    override func deleteToBeginningOfLine(_ sender: Any?) {
        delete(.backspace) { moveToLeftEndOfLineAndModifySelection(sender) }
    }

    override func deleteToEndOfLine(_ sender: Any?) {
        delete(.forwardDelete) { moveToRightEndOfLineAndModifySelection(sender) }
    }

    /// Deletes up to where `extend` moves the end of the selection, or like `key` when that is nowhere: at the start of
    /// a line there are only marks before the cursor.
    private func delete(_ key: EditorKey, extend: () -> Void) {
        let cursor = selectedRange()
        if cursor.length == 0 {
            let document = page.document
            let line = document.lines[document.line(at: cursor.location)]
            if key == .backspace, !document.showsAnything(in: line.start..<max(line.start, cursor.location)) {
                press(key)
                return
            }
            extend()
        }
        press(selectedRange().length == 0 ? key : .clear)
    }

    // MARK: Pasteboard

    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }

    override func writeSelection(to pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard type == .string, let range = Range(selectedRange()), !range.isEmpty else { return false }
        return pasteboard.setString(page.document.markdown(in: range), forType: .string)
    }

    override func readSelection(from pasteboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard let text = pasteboard.string(forType: .string) else { return false }
        press(.paste(text))
        return true
    }

    override func cut(_ sender: Any?) {
        guard selectedRange().length > 0 else { return }
        copy(sender)
        press(.clear)
    }
}
#endif
