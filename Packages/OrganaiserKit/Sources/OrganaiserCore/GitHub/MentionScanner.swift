import Foundation

/// Finds Task keys and magic words in text. The words are Linear's.
enum MentionScanner {
    private static let words: [(kind: TaskMention.Kind, words: [String])] = [
        (.closing, [
            "close", "closes", "closed", "closing",
            "fix", "fixes", "fixed", "fixing",
            "resolve", "resolves", "resolved", "resolving",
            "complete", "completes", "completed", "completing",
            "implement", "implements", "implemented", "implementing"
        ]),
        (.notClosing, ["ref", "refs", "references", "part of", "contributes to", "toward", "towards"]),
        (.relation, ["relates to", "related to"]),
        (.skip, ["skip", "ignore"])
    ]

    private static let kinds: [String: TaskMention.Kind] = Dictionary(
        uniqueKeysWithValues: words.flatMap { entry in entry.words.map { ($0, entry.kind) } })

    /// `ORG-12`: a possible Project key or `T`, and a number as Organaiser writes it. Not part of
    /// a longer word or number, nor a version such as `iOS-18.2`.
    private static let keyPattern =
        #"(?<![\p{L}\p{N}])(?:T|[A-Z]{2,10})-[1-9][0-9]*(?!\.?[0-9])(?!\p{L})"#

    private static let key = expression(keyPattern)

    /// A magic word and the keys after it: "Fixes ORG-1, ORG-2 and ORG-3", also with a colon,
    /// brackets or Markdown around the keys. The word and its first key are on one line.
    private static let phrase: NSRegularExpression = {
        let word = kinds.keys.sorted { $0.count > $1.count }
            .map { $0.replacingOccurrences(of: " ", with: #"[ \t]+"#) }.joined(separator: "|")
        let closingMarks = #"[`*_\])]*(?:\([^()\s]*\))?"#
        let separator = #"\s*(?:,\s*(?:and\s+|&\s*)?|and\s+|&\s*)[`*_\[(]*"#
        return expression(
            #"(?<![\p{L}\p{N}])("# + word + #")[ \t:`*_\[(]+("# + keyPattern
                + "(?:" + closingMarks + separator + keyPattern + ")*)")
    }()

    private static let hiddenMarkdown = expression(#"<!--[\s\S]*?(?:-->|\z)|^[ \t]*```[\s\S]*?(?:^[ \t]*```|\z)"#)

    static func bareKeys(in text: String) -> [TaskMention] {
        keys(in: text).map { TaskMention(key: $0, kind: .closing, hasMagicWord: false) }
    }

    static func keysAfterMagicWords(in text: String) -> [TaskMention] {
        matches(of: phrase, in: text).flatMap { match -> [TaskMention] in
            let word = match[1].lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard let kind = kinds[word] else { return [] }
            return keys(in: match[2]).map { TaskMention(key: $0, kind: kind, hasMagicWord: true) }
        }
    }

    /// Markdown without its comments and fenced code: templates and examples name no Tasks.
    static func visibleText(ofMarkdown text: String) -> String {
        hiddenMarkdown.stringByReplacingMatches(
            in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "\n")
    }

    private static func keys(in text: String) -> [TaskKey] {
        matches(of: key, in: text).compactMap { match in
            let parts = match[0].split(separator: "-")
            guard parts.count == 2, let number = Int(parts[1]) else { return nil }
            return TaskKey(prefix: String(parts[0]), number: number)
        }
    }

    /// The text of every match and its groups.
    private static func matches(of expression: NSRegularExpression, in text: String) -> [[String]] {
        expression.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { match in
            (0..<match.numberOfRanges).map { index in
                Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
            }
        }
    }

    private static func expression(_ pattern: String) -> NSRegularExpression {
        do {
            return try NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .anchorsMatchLines])
        } catch {
            preconditionFailure("Invalid pattern: \(pattern)")
        }
    }
}
