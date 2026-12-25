#if canImport(AppKit)
import AppKit
import OrganaiserCore

/// The keys with Command, the menu of blocks and the field for links.
extension NoteTextView {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown, window?.firstResponder === self, !hasMarkedText() else {
            return super.performKeyEquivalent(with: event)
        }
        // What the key means with Command, which is a Latin letter also on a Russian keyboard.
        let letter = event.characters(byApplyingModifiers: .command) ?? event.charactersIgnoringModifiers
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        switch (letter?.lowercased(), modifiers) {
        case ("b", .command): press(.bold)
        case ("i", .command): press(.italic)
        case ("k", [.command, .shift]): askForLink()
        case ("u", [.command, .shift]): press(.tick)
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }

    // MARK: The menu of blocks

    func updateMenu() {
        guard !isAskingForLink else { return }
        guard let menu = page.editor.menu, window?.firstResponder === self else { return panel.close() }
        let content = BlockMenuView(menu: menu) { [weak self] entry in
            guard let self, let edit = page.editor.choose(entry) else { return }
            make(edit)
        }
        let line = page.document.line(at: selectedRange().location)
        if !panel.show(content, size: content.size, line: line) { page.editor.closeMenu() }
    }

    /// Up and Down move in the menu while it is open.
    func moveInMenu(by step: Int) -> Bool {
        guard page.editor.menu != nil else { return false }
        page.editor.moveInMenu(by: step)
        updateMenu()
        if let menu = page.editor.menu { announce(menu.hits[menu.index].name) }
        return true
    }

    private func announce(_ text: String) {
        NSAccessibility.post(element: self, notification: .announcementRequested, userInfo: [
            .announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue
        ])
    }

    // MARK: Links

    /// Makes the selected text a link, or changes the one at the cursor.
    func askForLink() {
        guard let range = Range(selectedRange()), !isAskingForLink else { return }
        let index = page.document.line(at: range.lowerBound)
        guard ![.title, .code, .fence(opens: true)].contains(page.document.lines[index].kind) else { return }
        page.editor.closeMenu()
        updateMenu()
        let old = page.document.link(at: range)?.address
        let field = LinkField(
            address: old,
            open: { [weak self] in
                guard let self, let url = old.flatMap(URL.init(string:)) else { return }
                _ = textView(self, clickedOnLink: url, at: range.lowerBound)
            },
            finish: { [weak self] in self?.finishLink($0) },
            leave: { [weak self] in self?.leaveLink() })
        isAskingForLink = panel.show(field, size: LinkField.size, line: index)
    }

    private func finishLink(_ address: String?) {
        guard isAskingForLink else { return }
        window?.makeFirstResponder(self)
        isAskingForLink = false
        panel.close()
        if let address { press(.link(address)) }
    }

    /// The keyboard went on to something else than this text.
    private func leaveLink() {
        guard isAskingForLink else { return }
        isAskingForLink = false
        panel.close()
        if window?.firstResponder !== self { actions?.end() }
    }
}
#endif
