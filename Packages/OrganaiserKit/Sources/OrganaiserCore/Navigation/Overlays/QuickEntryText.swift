/// What is written in quick entry, and which of it was said.
struct QuickEntryText {
    var text: String {
        // Another text is written now.
        didSet { if text.trimmed.isEmpty { dictated = nil } }
    }
    private var dictated: Dictated?

    private struct Dictated {
        /// Everything that was said, word for word.
        var words: String
        /// What was written before.
        let before: String
    }

    init(_ text: String = "") { self.text = text }

    /// What was said; nil when all of it was typed.
    var words: String? { dictated?.words }

    /// Adds words that were said just now.
    mutating func add(_ words: String) {
        guard !words.isEmpty else { return }
        let last = dictated ?? Dictated(words: "", before: text)
        text = DictationText.joining(text, words, with: " ")
        dictated = Dictated(words: DictationText.joining(last.words, words, with: " "), before: last.before)
    }

    /// The text of the Note. Words that the user changed stay as they are now.
    var noteText: String {
        guard let dictated, text == DictationText.joining(dictated.before, dictated.words, with: " ") else {
            return DictationText.withTitle(text)
        }
        return DictationText.text(dictated.words, after: dictated.before)
    }

    /// Puts back what could not be saved, before what was written meanwhile.
    mutating func putBack(_ earlier: QuickEntryText) {
        let written = text
        self = earlier
        text = DictationText.joining(earlier.text, written, with: "\n")
    }
}
