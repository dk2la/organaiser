import Foundation

/// Every Capture of the user's words has a Note. A dictation is written into one from the start; earlier versions kept
/// Captures beside the Notes, and each of those gets a Note here, with the id of the Capture and its date. The id is
/// the link between the two: the Capture stays as it was stored.
///
/// These Notes follow from the Captures alone, so every device works out the same ones whenever data is loaded or
/// merged, and they are not saved: nothing can overwrite what the user did on another device, and there is nothing to
/// sync or to log. The first change of such a Note saves it, and from then on it is a Note like any other.
///
/// A Note that is in the data, also in Trash, is never touched. One that was deleted for good is not made again: the
/// Activity log tells which those are.
extension TrackerState {
    /// What is not stored about the Notes of Captures.
    struct CaptureNotes: Hashable, Sendable {
        /// Those that nobody has changed: they are in no store.
        var made: Set<Note.ID> = []
        /// Those that a change removed, for as long as the Activity log may not tell it yet.
        var removed: Set<Note.ID> = []
        /// The stored version of those that are shown with the words of their Capture (see `fillWaitingNotes`).
        var waiting: [Note.ID: Note] = [:]
    }

    /// Call after a Note was stored or removed.
    mutating func noteChanged(_ id: Note.ID) {
        captureNotes.made.remove(id)
        captureNotes.waiting[id] = nil
        if notes[id] == nil { captureNotes.removed.insert(id) } else { captureNotes.removed.remove(id) }
    }

    /// Works out the Notes of the Captures that have none, from the records as they are now.
    mutating func makeNotesOfCaptures() {
        for id in captureNotes.made { notes[id] = nil }
        captureNotes.made = []
        // Without its Capture there is nothing to make a Note of. Should both come back, it is a new one.
        captureNotes.removed = captureNotes.removed.filter { captures[$0] != nil }
        let missing = captures.values.filter {
            $0.noteID == nil && notes[$0.id] == nil && !captureNotes.removed.contains($0.id)
        }.compactMap(\.madeNote)
        if !missing.isEmpty {
            let deleted = notesDeletedForGood
            for note in missing where !deleted.contains(note.id) {
                notes[note.id] = note
                captureNotes.made.insert(note.id)
            }
        }
        fillWaitingNotes()
    }

    /// Every Note that was deleted for good at some time. One that came back by an undo is in the data.
    private var notesDeletedForGood: Set<Note.ID> {
        Set(activityLog.lazy.flatMap(\.marks).compactMap { $0.kind == .note && $0.isRemoved ? $0.id : nil })
    }

    /// A Note that the user wrote in while its audio waited still says so after an earlier version transcribed the
    /// audio, which kept the words in the Capture alone. It is shown with them, but not saved: this device may not have
    /// the latest version of the Note.
    private mutating func fillWaitingNotes() {
        for (id, stored) in captureNotes.waiting { notes[id] = stored }
        captureNotes.waiting = [:]
        for capture in captures.values where capture.noteID == nil && !capture.transcript.trimmed.isEmpty {
            guard var note = notes[capture.id], DictationText.isWaiting(note.body),
                  let parts = NoteText.parts(
                    of: DictationText.filled(NoteText.text(of: note), with: capture.transcript)) else { continue }
            captureNotes.waiting[note.id] = note
            (note.title, note.body) = parts
            notes[note.id] = note
        }
    }
}

extension Capture {
    /// The Note that is made of a Capture without one; nil when there are neither words nor open Proposals to show, and
    /// no audio that waits.
    ///
    /// It must follow from the Capture alone. So it cannot say which device has the audio.
    var madeNote: Note? {
        let text = status.needsTranscription
            ? DictationText.waiting(after: transcript, deviceName: "") : DictationText.withTitle(transcript)
        let isUndecided = proposals.contains { $0.state == .pending }
        guard let (title, body) = NoteText.parts(of: text) ?? (isUndecided ? (DictationText.untitled, "") : nil)
        else { return nil }
        return Note(id: id, title: title, body: body, createdAt: createdAt)
    }
}
