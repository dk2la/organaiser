/// The one-line preview of a Note's text in the Note list (redesign prototype `.n p`): the text without its
/// Markdown marks (headings, lists, task boxes, quotes, code fences, emphasis), lines run together.
public enum NoteSnippet {
    /// The preview of `body`, at most `maxLength` characters, cut at a word boundary.
    public static func text(of body: String, maxLength: Int = 200) -> String {
        let words = body
            .components(separatedBy: .newlines)
            .map(plainLine)
            .joined(separator: " ")
            .split(whereSeparator: \.isWhitespace)
        var snippet = ""
        for word in words {
            let next = snippet.isEmpty ? String(word) : snippet + " " + word
            if next.count > maxLength {
                if snippet.isEmpty { snippet = String(word.prefix(maxLength)) }
                break
            }
            snippet = next
        }
        return snippet
    }

    /// One line without its block marks and inline emphasis marks.
    private static func plainLine(_ line: String) -> String {
        var text = Substring(line.trimmingCharacters(in: .whitespaces))
        if text.hasPrefix("```") || ["---", "***", "___"].contains(text) { return "" }
        text = text.drop { $0 == "#" }
        while text.first == ">" { text = text.dropFirst().drop { $0 == " " } }
        for bullet in ["- ", "* ", "+ "] where text.hasPrefix(bullet) {
            text = text.dropFirst(2)
            break
        }
        let digits = text.prefix { $0.isNumber }
        if !digits.isEmpty, text.dropFirst(digits.count).hasPrefix(". ") {
            text = text.dropFirst(digits.count + 2)
        }
        for box in ["[ ] ", "[x] ", "[X] "] where text.hasPrefix(box) {
            text = text.dropFirst(4)
            break
        }
        var plain = String(text)
        for mark in ["**", "__", "~~", "`", "*"] {
            plain = plain.replacingOccurrences(of: mark, with: "")
        }
        return plain
    }
}
