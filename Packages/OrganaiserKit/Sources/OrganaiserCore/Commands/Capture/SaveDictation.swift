import Foundation

/// Keeps a dictation as a Note at once, with the words as they were said. Its Capture has the words too, and waits for
/// AI to clean up the text and to look for Tasks and Events in it, which `RetryCapture` does. Both are one change, so
/// undoing it takes both away.
///
/// Not in `CommandCatalog`: an Agent has `create_note`.
public struct SaveDictation: Command {
    public static let name = "save_dictation"

    /// The id of the new Note, and of its Capture.
    public var note: Note.ID
    /// The text of the Note. The user may have changed the words in it before saving.
    public var text: String
    /// What was said, word for word.
    public var words: String
    public var projectID: Project.ID?
    /// The id of its entry in the Activity log.
    public var entryID: UUID

    public func execute(in context: inout CommandContext) throws(CommandError) -> Capture {
        _ = WriteNote(note: note, text: text, projectID: projectID, stretch: entryID).execute(in: &context)
        let dictation = Capture(id: note, transcript: words, createdAt: context.now, noteID: note)
        context.state.captures[dictation.id] = dictation
        return dictation
    }
}

/// Keeps a Note that was dictated without a network: the Note is there at once and says that its text follows, and a
/// queued Capture waits for its audio to be transcribed. The audio must already be in the pipeline's audio store on
/// this device, under the id of the Note. Both are one change, so undoing it takes both away.
///
/// Not in `CommandCatalog`: an Agent cannot record audio.
public struct QueueDictation: Command {
    public static let name = "queue_dictation"

    /// The id of the new Note, and of its Capture.
    public var note: Note.ID
    /// What was written before the dictation.
    public var text: String
    public var projectID: Project.ID?
    /// The device with the audio, which the Note names to the others.
    public var deviceName: String
    /// The id of its entry in the Activity log.
    public var entryID: UUID

    public func execute(in context: inout CommandContext) throws(CommandError) -> Capture {
        let text = DictationText.waiting(after: text, deviceName: deviceName)
        _ = WriteNote(note: note, text: text, projectID: projectID, stretch: entryID).execute(in: &context)
        let queued = Capture(id: note, transcript: "", createdAt: context.now, status: .queued, noteID: note)
        context.state.captures[queued.id] = queued
        return queued
    }
}
