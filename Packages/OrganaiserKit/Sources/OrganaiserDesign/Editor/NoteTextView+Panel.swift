#if canImport(AppKit)
import AppKit
import OrganaiserCore

/// The keys with Command, and those that move in the menu of blocks.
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
}
#endif
