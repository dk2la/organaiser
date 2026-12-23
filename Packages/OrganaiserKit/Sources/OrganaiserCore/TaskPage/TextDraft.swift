import Foundation

/// A text the user edits in place: what is in the field and what is stored. It differs from the stored text
/// while the user types; a change that arrives from elsewhere meanwhile never replaces it.
public struct TextDraft: Hashable, Sendable {
    /// What the field shows.
    public var text: String
    public private(set) var stored: String
    /// Whether the stored text changed elsewhere while the user was typing.
    public private(set) var changedElsewhere = false

    init(_ stored: String = "") {
        text = stored
        self.stored = stored
    }

    var hasChanges: Bool { text != stored }

    /// Takes over a stored text that may have changed elsewhere.
    mutating func receive(_ stored: String) {
        guard stored != self.stored else { return }
        if !hasChanges {
            text = stored
        } else {
            changedElsewhere = text != stored
        }
        self.stored = stored
    }

    /// Drops what the user typed for the stored text.
    public mutating func takeStored() {
        text = stored
        changedElsewhere = false
    }

    /// The field shows `text`, which is being saved. What the user types from now on is a new change.
    mutating func saving(_ text: String) {
        self.text = text
        stored = text
        changedElsewhere = false
    }

    /// Saving failed: `stored` is still what it was before, and the text counts as a change again.
    mutating func savingFailed(stored: String) {
        self.stored = stored
    }

    /// Saving `text` failed: the field is as it was `before`, except for what the user has typed since.
    mutating func savingFailed(_ text: String, before: TextDraft) {
        stored = before.stored
        if self.text == text { self.text = before.text }
    }
}
