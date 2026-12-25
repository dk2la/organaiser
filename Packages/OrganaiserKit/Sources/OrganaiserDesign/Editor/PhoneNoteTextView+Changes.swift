#if canImport(UIKit)
import OrganaiserCore
import UIKit

/// Changing the text: every way to do it goes through the editor.
extension NoteTextView {
    var isWriting: Bool { isFirstResponder }

    var selectedPlaces: Range<Int> { Range(selectedRange) ?? 0..<0 }

    func takeKeyboard() { becomeFirstResponder() }

    func open(_ address: URL) { UIApplication.shared.open(address) }

    func placeChanged() { bar.show(page.editor) }

    /// The button that opens the menu of blocks for what is written already, and closes it.
    func toggleBlocks() {
        page.editor.select(selectedPlaces)
        if page.editor.menu == nil { page.editor.openBlocks() } else { page.editor.closeMenu() }
        updateMenu()
        if page.editor.menu != nil { panel.readAloud() }
    }

    func selectAsItIs(_ range: NSRange) {
        guard range != selectedRange else { return }
        knownChanges += 1
        selectedRange = range
        knownChanges -= 1
    }

    func carryOut(_ edit: TextEdit) {
        guard !edit.range.isEmpty || !edit.text.isEmpty else { return selectAsItIs(NSRange(edit.selection)) }
        history.asOneStep(selecting: edit.selection) {
            replace([EditorHistory.Change(
                start: edit.range.lowerBound, old: Array(page.document.units[edit.range]), new: Array(edit.text.utf16)
            )], selecting: edit.selection)
        }
        textChanged()
        actions?.type(text)
    }

    /// Puts changes into the text, which the keyboard has to hear about.
    private func replace(_ changes: [EditorHistory.Change], selecting selection: Range<Int>) {
        knownChanges += 1
        inputDelegate?.textWillChange(self)
        for change in changes {
            textStorage.replaceCharacters(
                in: NSRange(location: change.start, length: change.old.count),
                with: String(decoding: change.new, as: UTF16.self))
        }
        inputDelegate?.textDidChange(self)
        selectAsItIs(NSRange(selection))
        isTextNew = false
        knownChanges -= 1
    }

    /// Undoes changes, or does them again.
    func apply(_ changes: [EditorHistory.Change], selecting selection: Range<Int>) {
        if markedTextRange != nil { unmarkText() }
        replace(changes, selecting: selection)
        page.editor.select(selection)
        page.editor.finish()
        textChanged()
        actions?.type(text)
        updateMenu()
        showCursor()
    }

    func textViewDidChange(_ textView: UITextView) {
        isTextNew = false
        if knownChanges == 0, markedTextRange == nil {
            page.editor.select(selectedPlaces)
            page.editor.finish()
            updateMenu()
        }
        textChanged()
        actions?.type(text)
        showCursor()
    }

    func textChanged() {
        spokenText = nil
        spokenBlocks = nil
        invalidateIntrinsicContentSize()
        redraw()
        placePrompts()
        textIsSettled()
    }

    // MARK: Typing

    /// The keyboard asks before it changes something, also when it corrects a word or pastes. What the editor would do
    /// differently, it does here.
    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        guard knownChanges == 0, markedTextRange == nil, let places = Range(range) else { return true }
        page.editor.select(selectedPlaces)
        guard let edit = edit(replacing: places, with: text) else { return false }
        guard !edit.isPlain else { return true }
        make(edit)
        return false
    }

    private func edit(replacing range: Range<Int>, with text: String) -> TextEdit? {
        let (cursor, document) = (selectedPlaces, page.document)
        if text.isEmpty, cursor.isEmpty, !range.isEmpty, range.upperBound == cursor.lowerBound {
            // Backspace. When it is held down it takes whole words; at the start of a line there are only marks.
            let character = (self.text as NSString).rangeOfComposedCharacterSequence(at: range.upperBound - 1)
            if range == Range(character) || !document.showsAnything(in: range) {
                return page.editor.edit(for: .backspace)
            }
        }
        guard range == cursor else { return page.editor.edit(replacing: range, with: text) }
        // Dictation says "new line" with a line break.
        return page.editor.edit(for: text.isEmpty ? .clear : text == "\n" ? .return : .text(text))
    }

    override func insertText(_ text: String) {
        guard markedTextRange == nil else { return super.insertText(text) }
        press(text == "\n" ? .return : .text(text)) { super.insertText(text) }
    }

    override func deleteBackward() {
        guard markedTextRange == nil else { return super.deleteBackward() }
        press(.backspace) { super.deleteBackward() }
    }

    /// An input method puts a word together. Marks that are selected have to go first.
    override func setMarkedText(_ markedText: String?, selectedRange selected: NSRange) {
        if markedTextRange == nil, selectedRange.length > 0 { press(.clear) }
        history.isComposing = true
        super.setMarkedText(markedText, selectedRange: selected)
        history.isComposing = markedTextRange != nil
    }

    override func unmarkText() {
        super.unmarkText()
        history.isComposing = false
    }

    // MARK: Pasteboard

    override func copy(_ sender: Any?) {
        guard !selectedPlaces.isEmpty else { return }
        UIPasteboard.general.string = page.document.markdown(in: selectedPlaces)
    }

    override func cut(_ sender: Any?) {
        guard !selectedPlaces.isEmpty else { return }
        copy(sender)
        press(.clear)
    }

    override func paste(_ sender: Any?) {
        guard let text = UIPasteboard.general.string else { return }
        press(.paste(text))
    }

    // MARK: Keys of a keyboard that is connected

    override var keyCommands: [UIKeyCommand]? {
        func command(
            _ input: String, _ modifiers: UIKeyModifierFlags = [], _ action: Selector
        ) -> UIKeyCommand {
            let command = UIKeyCommand(input: input, modifierFlags: modifiers, action: action)
            command.wantsPriorityOverSystemBehavior = true
            return command
        }
        var commands = [
            command(UIKeyCommand.inputEscape, [], #selector(leave)),
            command("b", .command, #selector(makeBold)), command("i", .command, #selector(makeItalic)),
            command("k", [.command, .shift], #selector(editLink)), command("u", [.command, .shift], #selector(tickBox)),
            command("\r", .shift, #selector(breakLine)),
            command("\t", [], #selector(moveIn)), command("\t", .shift, #selector(moveOut))
        ]
        if page.editor.menu != nil {
            commands += [
                command(UIKeyCommand.inputUpArrow, [], #selector(menuUp)),
                command(UIKeyCommand.inputDownArrow, [], #selector(menuDown))
            ]
        }
        return commands
    }

    @objc private func makeBold() { press(.bold) }
    @objc private func makeItalic() { press(.italic) }
    @objc private func editLink() { askForLink() }
    @objc private func tickBox() { press(.tick) }
    @objc private func breakLine() { press(.lineBreak) }
    @objc private func moveIn() { press(.tab) }
    @objc private func moveOut() { press(.backTab) }
    @objc private func menuUp() { moveInMenu(by: -1) }
    @objc private func menuDown() { moveInMenu(by: 1) }

    private func moveInMenu(by step: Int) {
        page.editor.moveInMenu(by: step)
        updateMenu()
        if let menu = page.editor.menu {
            UIAccessibility.post(notification: .announcement, argument: menu.hits[menu.index].name)
        }
    }
}
#endif
