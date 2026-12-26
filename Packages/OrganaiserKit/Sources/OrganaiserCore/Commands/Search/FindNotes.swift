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
        let texts = context.searchTexts
        return context.state.notes.values.compactMap { note -> (note: Note, isInTitle: Bool)? in
            guard !note.isInTrash else { return nil }
            let texts = texts.texts(of: note)
            guard readings.contains(where: texts.contains(every:)) else { return nil }
            return (note, readings.contains { $0.allSatisfy(texts.title.contains) })
        }.first(limit) {
            $0.isInTitle != $1.isInTitle ? $0.isInTitle : Note.mostRecentlyChangedFirst($0.note, $1.note)
        }.map(\.note)
    }
}

extension TypedText {
    /// The words of each reading of `text`, without empty ones.
    static func words(of text: String) -> [[FoldedText]] {
        readings(of: text).map(\.foldedWords).filter { !$0.isEmpty }
    }
}

extension String {
    /// Its words, to search for.
    var foldedWords: [FoldedText] { split(whereSeparator: \.isWhitespace).map { FoldedText(String($0)) } }
}
