import Foundation

/// A Note as the one text the user writes: its first line is the title, the rest the body. A Note whose first line is
/// empty takes its title from the first words, and still opens with that line empty.
public enum NoteText {
    /// The longest title made from the first words.
    private static let longestTitle = 50

    /// Begins the body of a Note whose first line is empty. Markdown shows nothing for it, and it tells such a Note
    /// from one that repeats its title in the text.
    private static let emptyFirstLine = " \n"

    /// The text to write in for a stored Note.
    public static func text(of note: Note) -> String {
        if note.body.hasPrefix(emptyFirstLine), note.title == firstWords(of: note.body) {
            return "\n" + note.body.dropFirst(emptyFirstLine.count)
        }
        let title = note.title.split(whereSeparator: \.isNewline).joined(separator: " ")
        return note.body.isEmpty ? title : title + "\n" + note.body
    }

    /// The title and the body of what was written; nil when there is nothing but white space.
    static func parts(of text: String) -> (title: String, body: String)? {
        let lineEnd = text.firstIndex(where: \.isNewline)
        let firstLine = String(text[..<(lineEnd ?? text.endIndex)]).trimmed
        let body = lineEnd.map { String(text[text.index(after: $0)...]) } ?? ""
        if !firstLine.isEmpty { return (firstLine, body) }
        return firstWords(of: body).map { ($0, emptyFirstLine + body) }
    }

    /// The first line that says something, without its Markdown marks and cut after a whole word; nil when there is no
    /// text.
    private static func firstWords(of body: String) -> String? {
        let lines = body.split(whereSeparator: \.isNewline).map { String($0).trimmed }.filter { !$0.isEmpty }
        guard let first = lines.first else { return nil }
        let plain = lines.lazy.map(withoutMarks).first { !$0.isEmpty } ?? first
        guard plain.count > longestTitle else { return plain }
        let start = plain.prefix(longestTitle + 1)
        let words = start.lastIndex(where: \.isWhitespace).map { start[..<$0] } ?? start.dropLast()
        return String(words).trimmed
    }

    private static func withoutMarks(_ line: String) -> String {
        line.replacing(/^(?:#{1,6}\s+|>\s*|[-*+]\s+|\d+[.)]\s+|\[[ xX]?\]\s*|```.*$|[-*_]{3,}$)+/, with: "")
            .replacing(/\*\*|__|~~|`/, with: "")
            .trimmed
    }
}
