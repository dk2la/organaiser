import Foundation
import Observation

/// The panel over other apps, without any UI: the global hotkey opens it and it listens at once. What was said becomes
/// a Note as soon as the user ends it, and the Tasks and Events found in it are added right there. What the user does
/// not wait for shows on a card later (`late`).
@MainActor
@Observable
public final class DictationPanelModel {
    public enum Stage: Hashable, Sendable {
        case listening
        /// The Note is there; AI cleans up its text and looks for Tasks and Events.
        case saving
        /// The Note with what was found in it.
        case result
        /// The Note is there without a network, and its text follows.
        case offline
        /// Nothing was recorded or saved; `problem` says why.
        case failed
    }

    /// nil while the panel is closed.
    public private(set) var stage: Stage?
    /// Why nothing was recorded or saved, or what went wrong although something was.
    public private(set) var problem: String?
    /// What was heard so far, or in the dictation that is being saved.
    public var words: String { dictation?.transcript.text ?? said }
    /// The Note, once AI is done with it.
    public private(set) var page: NotePageModel?
    /// What arrives after the panel was closed.
    public let late: LateResultsModel

    private var dictation: Dictation?
    private var said = ""
    /// The Note the panel is about.
    private var note: Note.ID?
    /// The changes that added something here, the latest last: what `⌘Z` takes back, one key press at a time.
    private var added: [[ActivityEntry.ID]] = []
    /// Why a dictation that is being saved broke off.
    @ObservationIgnored private var brokeOff: [Note.ID: String] = [:]

    /// Opens the page of the system settings where the user allows the microphone, and that of the app with the keys
    /// for speech and AI; the app sets both.
    @ObservationIgnored public var openMicrophoneSettings: @MainActor () -> Void = {}
    @ObservationIgnored public var openVoiceSettings: @MainActor () -> Void = {}
    /// Shows a Note in the main window; the app brings that forward.
    @ObservationIgnored public var showMainWindow: @MainActor () -> Void = {}

    public let commands: CommandLayer
    @ObservationIgnored private let tools: QuickEntryTools
    @ObservationIgnored private unowned let actions: TaskActionsModel
    @ObservationIgnored private var work: _Concurrency.Task<Void, Never>?
    @ObservationIgnored private var cleaning: _Concurrency.Task<Void, Never>?

    init(actions: TaskActionsModel, tools: QuickEntryTools) {
        self.actions = actions
        self.tools = tools
        commands = actions.tracker.commands
        late = LateResultsModel(commands: commands)
    }

    // MARK: Listening

    public var isListening: Bool { dictation?.isRecording ?? false }
    /// Since when the user has been speaking.
    public private(set) var start = Date.now
    /// Whether there is no network for what is being said: its words come later.
    public var isOffline: Bool { dictation?.isOffline ?? false }
    public private(set) var isMicrophoneDenied = false
    /// Whether the key for speech recognition is missing or was refused.
    public var needsKey: Bool { stage == .failed && problem.map(NoteFindingsModel.Problem.isAboutKey) == true }

    /// The hotkey and the menu bar icon: one press to start and one to end. A dictation that goes on in the main window
    /// is ended there.
    public func toggle() {
        if actions.quickEntry.isListening { return actions.quickEntry.save() }
        guard !actions.quickEntry.isStarting else { return }
        if stage == .listening { finish() } else { record() }
    }

    /// Begins another dictation. The result of the one before, if it is not there yet, comes on a card.
    func record() {
        leaveNote()
        let dictation = Dictation(recorder: tools.recorder, transcriber: tools.transcriber)
        dictation.onFailure = { [weak self, weak dictation] error in
            guard let self, let dictation, self.dictation === dictation else { return }
            end(because: error.localizedDescription)
        }
        self.dictation = dictation
        (problem, isMicrophoneDenied, said, start) = (nil, false, "", .now)
        stage = .listening
        enqueue { [self] in
            guard self.dictation === dictation else { return }
            let error = await dictation.start()
            guard self.dictation === dictation else {
                _ = await dictation.stop()  // The panel was closed while the system asked for the microphone.
                return
            }
            guard let error else { return }
            self.dictation = nil
            isMicrophoneDenied = error == .microphoneDenied
            // The panel has a button that leads to the setting.
            fail(isMicrophoneDenied ? QuickEntryModel.microphoneDeniedMessage : error.localizedDescription)
        }
    }

    /// Ends the dictation and saves it. The panel stays with the result.
    public func finish() { if stage == .listening { end() } }

    /// Escape and Close. What was said is saved, and what is not added stays under its Note.
    public func close() {
        guard let stage else { return }
        self.stage = nil
        if stage == .listening { end() } else { leaveNote() }
    }

    /// - Parameter reason: why it broke off, if the user did not end it.
    private func end(because reason: String? = nil) {
        guard let dictation else { return }
        self.dictation = nil
        said = dictation.transcript.text
        let id = UUID()
        brokeOff[id] = reason
        dictation.onFailure = { [weak self] in self?.brokeOff[id] = $0.localizedDescription }
        if stage == nil {
            late.wait(for: id)
        } else {
            note = id
            stage = .saving
        }
        enqueue { [self] in await save(dictation, as: id) }
    }

    /// Goes on without the Note in the panel. The user has not seen its result if it was still on its way.
    private func leaveNote() {
        if let note, page == nil { late.wait(for: note) }
        (note, page, added) = (nil, nil, [])
    }

    private func fail(_ reason: String) {
        (note, page) = (nil, nil)
        problem = reason
        stage = .failed
    }

    /// Tells why this dictation was not saved, also after the panel was closed. It does not disturb the next one.
    private func fail(_ id: Note.ID, _ reason: String) {
        late.forget(id)
        if stage == nil || note == id { fail(reason) } else { actions.toasts.show(reason) }
    }

    // MARK: Saving

    private func save(_ dictation: Dictation, as id: Note.ID) async {
        let outcome = await dictation.stop() ?? dictation.outcome
        let reason = brokeOff.removeValue(forKey: id)
        if case .offline(let audio)? = outcome { return await saveOffline(audio, as: id) }
        let words = dictation.transcript.text
        if note == id { said = words }
        guard !words.isEmpty else {
            // Who closes it before saying a word knows that nothing was saved.
            guard note == id || reason != nil else { return late.forget(id) }
            return fail(id, reason ?? QuickEntryModel.nothingHeardMessage)
        }
        var text = QuickEntryText()
        text.add(words)
        do {
            _ = try await commands.execute(command(for: text, words, as: id), as: .user)
        } catch {
            actions.quickEntry.keep(text)
            return fail(id, "Not saved. \(error.localizedDescription) The text is kept in Quick entry.")
        }
        if note == id { problem = reason.map { "What was heard is saved. \($0)" } }
        // The next dictation does not wait for AI.
        cleaning = _Concurrency.Task { [self] in
            _ = try? await commands.execute(RetryCapture(capture: id), as: .user)
            await show(id)
        }
    }

    private func command(for text: QuickEntryText, _ words: String, as id: Note.ID) -> SaveDictation {
        SaveDictation(note: id, text: text.noteText, words: words, projectID: nil, entryID: UUID())
    }

    private func saveOffline(_ audio: Data, as id: Note.ID) async {
        do {
            _ = try await CaptureService(commands: commands).queue(audio: audio, of: QueueDictation(
                note: id, text: "", projectID: nil, deviceName: tools.deviceName, entryID: UUID()))
        } catch {
            return fail(id, error.localizedDescription)
        }
        guard note == id else { return }
        late.wait(for: id)
        note = nil
        stage = .offline
    }

    /// The Note as AI left it, if the panel still waits for it.
    private func show(_ id: Note.ID) async {
        guard note == id, stage == .saving else { return }
        let page = NotePageModel(commands: commands, noteID: id)
        await page.refresh()
        guard note == id, stage == .saving else { return }
        self.page = page
        page.found.activate()
        stage = .result
    }

    // MARK: The result

    var found: NoteFindingsModel? { stage == .result ? page?.found : nil }

    /// Whether nothing is left to do here: the panel closes by itself after a moment, unless the pointer is on it.
    public var isDone: Bool {
        switch stage {
        case .offline: true
        case .result: found?.countLeft == 0 && problem == nil && page?.dictation.problem == nil
        case .listening, .saving, .failed, nil: false
        }
    }

    /// Whether `⌘Z` takes back something that was added here.
    public var canUndo: Bool { !added.isEmpty }

    /// Creates the Task or the Event of this row.
    public func add(_ row: NoteFindingsModel.Row.ID) { change { await $0.add(row) } }

    /// Creates the highlighted one: the one that is by the time those before it are added.
    func addHighlighted() {
        change { found in if let row = found.highlightedID { await found.add(row) } }
    }

    /// Keeps what the user has changed in a row.
    func saveEdit() {
        actions.enqueue { [self] in await found?.saveEdit() }
    }

    /// Creates all that are left.
    public func addAll() { change { await $0.addAll() } }

    private func change(_ add: @escaping @MainActor (NoteFindingsModel) async -> Void) {
        guard let found else { return }
        actions.enqueue { [self] in
            let last = await entries().first?.id
            await add(found)
            let new = await entries().prefix { $0.id != last }.filter { $0.commandName == ConfirmProposal.name }
            if !new.isEmpty, found === self.found { added.append(new.map(\.id)) }
        }
    }

    private func entries() async -> [ActivityEntry] {
        (try? await commands.execute(ListActivityLog(actor: .user), as: .user)) ?? []
    }

    /// Takes back what the last key press or click added.
    public func undo() {
        actions.enqueue { [self] in
            guard let found, let last = added.popLast() else { return }
            for entry in last { await actions.undoChange(entry) }
            await found.refresh()
            found.activate()
        }
    }

    /// Drops what the user does not want.
    public func dismiss(_ row: NoteFindingsModel.Row.ID) {
        guard let found else { return }
        actions.enqueue { await found.dismiss(row) }
    }

    /// Tries again what AI could not do.
    public func tryAgain() {
        guard let page, stage == .result else { return }
        cleaning = _Concurrency.Task {
            await page.finishDictation()
            await page.refresh()
            page.found.activate()
        }
    }

    /// Shows the Note in Organaiser.
    public func openNote() {
        guard let id = page?.noteID else { return }
        close()
        show(inMainWindow: id)
    }

    /// Shows the Note of a card in Organaiser.
    public func open(_ page: NotePageModel) {
        late.forget(page.noteID)
        show(inMainWindow: page.noteID)
    }

    private func show(inMainWindow id: Note.ID) {
        actions.navigator.perform(.showNote(id))
        showMainWindow()
    }

    // MARK: Work

    private func enqueue(_ change: @escaping @MainActor () async -> Void) {
        let last = work
        work = _Concurrency.Task {
            await last?.value
            await change()
        }
    }

    /// Ends a dictation that goes on, for one in the main window: there is one microphone. What was said is saved.
    func giveUpMicrophone() { if stage == .listening { close() } }

    /// Waits until the microphone is off and what was said is saved.
    func settle() async { await work?.value }

    /// Waits for AI and for what was added as well.
    func settleAll() async {
        await settle()
        await cleaning?.value
        await actions.settle()
        await late.settle()
    }
}

/// What was said until the app quits is saved.
extension DictationPanelModel: SavesTypedTexts {
    public var unsavedCommands: [any Command] {
        guard isListening else { return [] }
        var text = QuickEntryText()
        text.add(words)
        return text.words.map { [command(for: text, $0, as: UUID())] } ?? []
    }

    public func saveChangedTexts() async {}
    public func saveTexts() async { close() }
}
