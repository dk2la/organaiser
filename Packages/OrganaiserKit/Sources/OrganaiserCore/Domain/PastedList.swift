import Foundation

/// A list pasted from elsewhere, such as a chat or a document.
public enum PastedList {
    /// One title per line, without what marks a line of a list: a bullet, a number, a checkbox. Lines with nothing
    /// else are left out.
    public static func titles(in text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).compactMap { line in
            let title = line.replacing(mark, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            return title.isEmpty ? nil : title
        }
    }

    /// Marks that also start ordinary text need a space after them: “-5 degrees” and “1.5 litres” are titles.
    private static var mark: Regex<Substring> {
        #/
            ^\s*
            (?: [-*+–—](?=\s|$) | [•◦▪‣·●○] )? \s*
            (?: (?: \d+(?:\.\d+)*[.\)] | \(\d+\) )(?=\s|$) )? \s*
            (?: \[[\x20xX]?\](?=\s|$) | [☐☑☒□✓✔✅]\u{FE0F}? )?
        /#
    }
}
