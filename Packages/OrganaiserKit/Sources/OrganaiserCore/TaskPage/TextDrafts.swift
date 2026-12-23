/// The texts of several records edited in place, such as the names of labels: a `TextDraft` for each. Saving takes a
/// text without the white space around it.
public struct TextDrafts<ID: Hashable & Sendable>: Hashable, Sendable {
    private var drafts: [ID: TextDraft] = [:]
    /// The records whose text is being saved. What is stored for them may still be the old text.
    private var saving: Set<ID> = []

    /// A text on its way to be saved.
    struct Saving {
        /// What is saved.
        let text: String
        /// What was in the field, and what was stored.
        fileprivate let typed: String
        fileprivate let before: String
    }

    /// Whether an empty text is saved, as for a description. An empty name goes back to the stored one.
    private let allowsEmpty: Bool

    init(allowsEmpty: Bool = false) {
        self.allowsEmpty = allowsEmpty
    }

    /// What the field of a record shows. A record that is gone has none.
    public subscript(id: ID) -> String {
        get { drafts[id]?.text ?? "" }
        set { drafts[id]?.text = newValue }
    }

    /// Takes over what is stored now, keeping what the user is typing.
    mutating func receive(_ stored: [(id: ID, text: String)]) {
        var new: [ID: TextDraft] = [:]
        for (id, text) in stored {
            var draft = drafts[id] ?? TextDraft(text)
            if !saving.contains(id) { draft.receive(text) }
            new[id] = draft
        }
        drafts = new
    }

    /// Drops what the user typed for the stored text.
    public mutating func takeStored(_ id: ID) { drafts[id]?.takeStored() }

    /// The text to save; nil when there is nothing to save.
    func change(of id: ID) -> String? {
        guard let draft = drafts[id], draft.hasChanges else { return nil }
        let text = draft.text.trimmed
        return text == draft.stored.trimmed || (text.isEmpty && !allowsEmpty) ? nil : text
    }

    /// Starts to save the text. When there is nothing to save it returns nil, and the field shows the stored text
    /// again, unless the user is only leaving the app and may be in the middle of it.
    mutating func startSaving(_ id: ID, leavingApp: Bool = false) -> Saving? {
        guard let text = change(of: id), let draft = drafts[id] else {
            if !leavingApp { takeStored(id) }
            return nil
        }
        drafts[id]?.saving(text)
        saving.insert(id)
        return Saving(text: text, typed: draft.text, before: draft.stored)
    }

    /// Every `startSaving` ends with this one. When it failed, the text counts as a change again.
    /// - Parameter takesBack: whether a refused text gives way to the stored one. What was typed since then stays.
    mutating func endSaving(_ id: ID, _ saving: Saving, succeeded: Bool, takesBack: Bool = false) {
        self.saving.remove(id)
        guard !succeeded else { return }
        drafts[id]?.savingFailed(stored: saving.before)
        if drafts[id]?.text == saving.text { drafts[id]?.text = takesBack ? saving.before : saving.typed }
    }
}
