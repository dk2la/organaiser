import Observation

/// What a dictated Note keeps of the dictation, without any UI: the words as they were said, and whether AI still has
/// to clean up the text. It is stored with the Note, so every device tells the same.
@MainActor
@Observable
public final class NoteDictationModel {
    /// What was said, word for word; nil for a Note that was not dictated or has no text yet.
    public private(set) var transcript: String?
    /// Whether AI cleans up the text now, here or on another device.
    public private(set) var isCleaning = false
    /// Why the text is still as it was said, or not there at all. `tryAgain()` goes on from there.
    public private(set) var problem: NoteFindingsModel.Problem?
    /// The reason in it, as the search for Tasks may give it too.
    public private(set) var reason: String?
    /// Whether the text is there and AI has not cleaned it up.
    public private(set) var canCleanUp = false
    public private(set) var isShowingTranscript = false

    @ObservationIgnored private let commands: CommandLayer
    @ObservationIgnored private let noteID: Note.ID
    @ObservationIgnored private var isTrying = false

    init(commands: CommandLayer, noteID: Note.ID) {
        self.commands = commands
        self.noteID = noteID
    }

    /// Shows what is stored now.
    func refresh() async {
        guard let stored = try? await commands.execute(GetDictation(note: noteID), as: .user) else { return }
        show(stored)
    }

    private func show(_ stored: GetDictation.Dictation?) {
        let status = stored?.capture.status
        transcript = status?.needsTranscription == false ? stored?.capture.transcript : nil
        if transcript == nil { isShowingTranscript = false }
        isCleaning = isTrying || status == .transcribed
        canCleanUp = false
        (problem, reason) = (nil, nil)
        guard !isTrying else { return }
        switch status {
        case .transcriptionFailed(let reason):
            show("The dictation could not be written down.", because: reason)
        case .failed(let reason) where stored?.isAsSaid == true:
            canCleanUp = true
            show("This is the text as you said it.", because: reason)
        case .queued, .transcribed, .processed, .failed, nil: break
        }
    }

    private func show(_ state: String, because reason: String) {
        self.reason = reason
        problem = NoteFindingsModel.Problem(
            message: "\(state) \(reason)", fix: NoteFindingsModel.Problem.isAboutKey(reason) ? .openSettings : .tryAgain)
    }

    /// Writes the dictation down, cleans it up and looks for Tasks and Events in it, whatever of that failed.
    public func tryAgain() async {
        guard !isTrying else { return }
        isTrying = true
        await refresh()
        var failure: CaptureError?
        do {
            _ = try await CaptureService(commands: commands).retry(noteID)
        } catch {
            failure = error
        }
        isTrying = false
        await refresh()
        switch failure {
        // The Note tells it.
        case .proposalsFailed, .transcriptionFailed, .offline, nil: break
        case let other?: problem = NoteFindingsModel.Problem(message: other.localizedDescription, fix: .tryAgain)
        }
    }

    // MARK: The transcript

    public func showTranscript() { isShowingTranscript = transcript != nil }

    /// Returns whether it was shown.
    @discardableResult
    public func hideTranscript() -> Bool {
        defer { isShowingTranscript = false }
        return isShowingTranscript
    }
}
