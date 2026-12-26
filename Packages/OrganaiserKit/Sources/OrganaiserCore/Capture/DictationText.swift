import Foundation

/// The text of a dictated Note.
enum DictationText {
    /// What AI made of the words of a dictation, so that they read well.
    struct Cleaned: Hashable, Sendable {
        var title: String
        /// Empty when the title says it all.
        var text: String

        /// As a Note of their own.
        var note: String { text.isEmpty ? title : title + "\n" + text }
        /// After something the user wrote, which has the title already.
        var words: String { text.isEmpty ? title : text }
    }

    // MARK: Without a network

    private static let waitingStart = "The text of this dictation follows."
    /// The title of a dictation without words.
    static let untitled = "Dictation"

    /// The text of a Note until its audio is transcribed: what was written before, and which device has the audio.
    static func waiting(after written: String, deviceName: String) -> String {
        let device = deviceName.isEmpty ? "the device it was recorded on" : deviceName
        let title = written.trimmed.isEmpty ? untitled : written.trimmed
        return "\(title)\n\(waitingStart) Its audio is on \(device)."
    }

    /// Whether the text says that the words are still to come.
    static func isWaiting(_ text: String) -> Bool {
        text.split(whereSeparator: \.isNewline).contains { $0.hasPrefix(waitingStart) }
    }

    /// The text of such a Note with the words where that line is, or at the end if the user removed it.
    static func filled(_ text: String, with words: String, cleaned: Cleaned? = nil) -> String {
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard var place = lines.firstIndex(where: { $0.hasPrefix(waitingStart) }) else {
            return joining(text, cleaned?.words ?? words, with: "\n")
        }
        if place == 1, lines[0] == untitled {
            lines.removeFirst()
            place = 0
        }
        let isStart = lines[..<place].allSatisfy(\.trimmed.isEmpty)
        lines[place] = isStart ? cleaned?.note ?? withTitle(words) : cleaned?.words ?? words
        return lines.joined(separator: "\n")
    }

    // MARK: The words as they were said

    /// The text of a new Note: the words after what was written before them. That is the title of a longer text.
    static func text(_ words: String, after written: String) -> String {
        if written.trimmed.isEmpty { return withTitle(words) }
        let isLong = written.count + words.count > longestTitle && !written.contains(where: \.isNewline)
        return isLong ? written.trimmed + "\n" + words : joining(written, words, with: " ")
    }

    static func joining(_ text: String, _ more: String, with separator: String) -> String {
        if text.trimmed.isEmpty { return more }
        if more.isEmpty { return text }
        return text.last?.isWhitespace == true ? text + more : text + separator + more
    }

    /// A long text in one line begins with its first clause as the title, so that the title is not all of it.
    static func withTitle(_ text: String) -> String {
        let text = text.trimmed
        guard text.count > longestTitle, !text.contains(where: \.isNewline),
              // "Um" and the like are no title.
              let end = text.matches(of: /[,.!?;:…]\s+/).first(where: { text[..<$0.range.lowerBound].count > 4 })
        else { return text }
        let mark = text[end.range.lowerBound]
        let title = text[..<end.range.lowerBound] + (["!", "?"].contains(mark) ? String(mark) : "")
        let rest = text[end.range.upperBound...]
        guard !String(title).trimmed.isEmpty, let first = rest.first else { return text }
        return String(title).trimmed + "\n" + first.uppercased() + rest.dropFirst()
    }

    private static let longestTitle = 60

    // MARK: The cleaned text

    /// Whether the words are still in the text as they were said.
    static func isAsSaid(_ words: String, in text: String) -> Bool { place(of: words, in: text) != nil }

    /// The text with the cleaned words in place of those that were said; nil when the user changed these. Everything
    /// else stays as it is.
    static func cleaned(_ text: String, of words: String, to cleaned: Cleaned) -> String? {
        guard let place = place(of: words, in: text) else { return nil }
        let before = String(text[..<place.lowerBound])
        let after = text[place.upperBound...]
        if before.trimmed.isEmpty { return cleaned.note + after }
        // On a line of their own after what the user wrote.
        let end = before.lastIndex { !$0.isWhitespace || $0.isNewline } ?? before.startIndex
        return before[...end] + (before[end].isNewline ? "" : "\n") + cleaned.words + after
    }

    private static func place(of words: String, in text: String) -> Range<String.Index>? {
        guard !words.trimmed.isEmpty else { return nil }
        for said in [withTitle(words), words] {
            guard let place = text.range(of: said, options: [.backwards, .literal]) else { continue }
            let startsWord = place.lowerBound == text.startIndex
                || text[text.index(before: place.lowerBound)].isWhitespace
            // What the user wrote right after them goes on with them.
            let endsLine = place.upperBound == text.endIndex || text[place.upperBound].isNewline
            if startsWord, endsLine { return place }
        }
        return nil
    }
}
