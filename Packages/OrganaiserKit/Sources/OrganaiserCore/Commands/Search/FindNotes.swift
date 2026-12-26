import Foundation

/// Finds Notes while the user types, for the command palette: those with the words in the title first, then the one
/// changed last. It is not in the catalog: Agents use `ListNotes`.
struct FindNotes: Query {
    static let name = "find_notes"

    var text: String
    var limit: Int

    func execute(in context: inout CommandContext) throws(CommandError) -> [Note] {
        let readings = TypedText.words(of: text)
        guard !readings.isEmpty else { return [] }
        let notes = context.state.notes.values.filter { note in
            !note.isInTrash && readings.contains { note.contains(every: $0) }
        }
        let sorted = notes.map { note in
            (note: note, isInTitle: readings.contains { note.title.contains(every: $0) })
        }.sorted {
            $0.isInTitle != $1.isInTitle ? $0.isInTitle : Note.mostRecentlyChangedFirst($0.note, $1.note)
        }
        return sorted.prefix(limit).map(\.note)
    }
}

extension TypedText {
    /// The words of each reading of `text`, without empty ones.
    static func words(of text: String) -> [[String]] {
        readings(of: text).map { $0.split(whereSeparator: \.isWhitespace).map(String.init) }.filter { !$0.isEmpty }
    }
}

extension String {
    /// Whether it contains each of `words`, ignoring case and accents.
    func contains(every words: [String]) -> Bool {
        words.allSatisfy { range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
}
