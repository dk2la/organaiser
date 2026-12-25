import OrganaiserCore

/// The one-line preview of a Note's text in the Note list (redesign prototype `.n p`): the text as the editor shows
/// it, without its Markdown marks, lines run together.
public enum NoteSnippet {
    /// The preview of `body`, at most `maxLength` characters, cut at a word boundary.
    public static func text(of body: String, maxLength: Int = 200) -> String {
        let document = MarkdownDocument(start(of: body, atLeast: maxLength * 5), hasTitle: false)
        let words = document.shownText(in: 0..<document.units.count).split(whereSeparator: \.isWhitespace)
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

    /// Whole lines from the top, so that a long Note is not read to its end for each row, and no link is cut in two.
    private static func start(of body: String, atLeast length: Int) -> String {
        guard let end = body.index(body.startIndex, offsetBy: length, limitedBy: body.endIndex) else { return body }
        return String(body[..<(body[end...].firstIndex(where: \.isNewline) ?? body.endIndex)])
    }
}
