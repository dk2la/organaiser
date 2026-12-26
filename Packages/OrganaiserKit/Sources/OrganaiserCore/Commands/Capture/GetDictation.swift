/// The Capture of a dictated Note; nil when the Note was not dictated.
///
/// Not in `CommandCatalog`: an Agent has `list_captures`.
struct GetDictation: Query {
    static let name = "get_dictation"

    var note: Note.ID

    struct Dictation: Hashable, Sendable {
        var capture: Capture
        /// Whether the words are still in the Note as they were said.
        var isAsSaid: Bool
    }

    func execute(in context: inout CommandContext) throws(CommandError) -> Dictation? {
        guard let capture = context.state.captures[note], capture.isDictation else { return nil }
        let text = context.state.notes[note].map(NoteText.text) ?? ""
        return Dictation(
            capture: capture, isAsSaid: DictationText.isAsSaid(capture.transcript, in: text))
    }
}
