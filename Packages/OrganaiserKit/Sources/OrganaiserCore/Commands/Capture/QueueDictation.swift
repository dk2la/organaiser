import Foundation

/// Keeps a Note that was dictated without a network: the Note is there at once and says that its text follows, and a
/// queued Capture with the Note as its source waits for its audio to be transcribed. Its audio must already be in the
/// pipeline's audio store on this device. Both are one change, so undoing it takes both away.
///
/// Not in `CommandCatalog`: an Agent cannot record audio.
public struct QueueDictation: Command {
    public static let name = "queue_dictation"

    public var note: Note.ID
    /// What was typed before the dictation.
    public var text: String
    public var projectID: Project.ID?
    /// The id of the new Capture, under which its audio was saved.
    public var capture: Capture.ID
    /// The device with the audio, which the Note names to the others.
    public var deviceName: String
    /// The id of its entry in the Activity log.
    public var entryID: UUID

    public func execute(in context: inout CommandContext) throws(CommandError) -> Capture {
        let text = DictationText.joining(text, DictationText.placeholder(deviceName: deviceName), with: "\n")
        _ = WriteNote(note: note, text: text, projectID: projectID, stretch: entryID).execute(in: &context)
        let queued = Capture(id: capture, transcript: "", createdAt: context.now, status: .queued, noteID: note)
        context.state.captures[queued.id] = queued
        return queued
    }
}

/// The text of a dictated Note.
enum DictationText {
    private static let placeholderStart = "The text of this dictation follows."

    /// Stands in the Note until the audio is transcribed.
    static func placeholder(deviceName: String) -> String {
        placeholderStart + " Its audio is on " + (deviceName.isEmpty ? "the device it was recorded on" : deviceName) + "."
    }

    /// `text` with the transcript where the placeholder is, or at the end if the user removed that.
    static func filled(_ text: String, with transcript: String) -> String {
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard let place = lines.firstIndex(where: { $0.hasPrefix(placeholderStart) }) else {
            return joining(text, transcript, with: "\n")
        }
        lines[place] = transcript
        return withTitle(lines.joined(separator: "\n"))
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
              let end = text.firstMatch(of: /[,.!?;:…]\s+/) else { return text }
        let mark = text[end.range.lowerBound]
        let title = text[..<end.range.lowerBound] + (["!", "?"].contains(mark) ? String(mark) : "")
        let rest = text[end.range.upperBound...]
        guard !title.isEmpty, let first = rest.first else { return text }
        return title + "\n" + first.uppercased() + rest.dropFirst()
    }

    private static let longestTitle = 60
}
