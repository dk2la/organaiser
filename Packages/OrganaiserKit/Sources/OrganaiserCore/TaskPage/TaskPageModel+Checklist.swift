import Foundation

/// The Checklist items: each text is edited in place and saved when its field is left.
extension TaskPageModel {
    public var checklist: [ChecklistItem] { details?.task.checklistItems ?? [] }

    // MARK: Texts

    /// What the field of an item shows.
    public func text(of item: ChecklistItem.ID) -> String { itemDrafts[item]?.text ?? "" }

    public func setText(_ text: String, of item: ChecklistItem.ID) { itemDrafts[item]?.text = text }

    /// Saves the text of an item when it changed. An empty one goes back to the stored text.
    public func saveItem(_ item: ChecklistItem.ID, leavingApp: Bool = false) async {
        guard let draft = itemDrafts[item] else { return }
        guard let new = newText(of: item) else {
            if !leavingApp { itemDrafts[item]?.takeStored() }
            return
        }
        itemDrafts[item]?.saving(new)
        await run(EditChecklistItem(task: reference, item: item, title: new), quietly: leavingApp) {
            itemDrafts[item]?.savingFailed(new, before: draft)
        }
    }

    /// Adds `newItem` at the end and empties the field for the next one.
    public func addItem() async {
        let text = newItemText
        guard !text.isEmpty else { return }
        newItem = ""
        await run(AddChecklistItem(task: reference, title: text)) {
            if newItem.isEmpty { newItem = text }
        }
    }

    var unsavedItemCommands: [any Command] {
        let edits: [any Command] = checklist.compactMap { item in
            newText(of: item.id).map { EditChecklistItem(task: reference, item: item.id, title: $0) }
        }
        return newItemText.isEmpty ? edits : edits + [AddChecklistItem(task: reference, title: newItemText)]
    }

    /// Takes over the stored items, keeping what the user is typing.
    func receiveItems(_ items: [ChecklistItem]) {
        itemDrafts = Dictionary(uniqueKeysWithValues: items.map { item in
            var draft = itemDrafts[item.id] ?? TextDraft(item.title)
            draft.receive(item.title)
            return (item.id, draft)
        })
    }

    private var newItemText: String { newItem.trimmed }

    /// The text to save for an item; nil when there is nothing to save.
    private func newText(of item: ChecklistItem.ID) -> String? {
        guard let draft = itemDrafts[item], draft.hasChanges else { return nil }
        let text = draft.text.trimmed
        return text.isEmpty || text == draft.stored ? nil : text
    }

    // MARK: Actions

    public func setDone(_ item: ChecklistItem.ID, _ isDone: Bool) async {
        await run(SetChecklistItemDone(task: reference, item: item, isDone: isDone))
    }

    public func canMoveItem(_ item: ChecklistItem.ID, by step: Int) -> Bool {
        checklist.firstIndex { $0.id == item }.map { checklist.indices.contains($0 + step) } ?? false
    }

    public func moveItem(_ item: ChecklistItem.ID, by step: Int) async {
        guard canMoveItem(item, by: step), let index = checklist.firstIndex(where: { $0.id == item }) else { return }
        await run(MoveChecklistItem(task: reference, item: item, position: index + step))
    }

    public func removeItem(_ item: ChecklistItem.ID) async {
        await run(RemoveChecklistItem(task: reference, item: item))
    }

    /// Makes the item a subtask.
    public func promoteItem(_ item: ChecklistItem.ID) async {
        await saveItem(item)
        await run(PromoteChecklistItem(task: reference, item: item))
    }
}
