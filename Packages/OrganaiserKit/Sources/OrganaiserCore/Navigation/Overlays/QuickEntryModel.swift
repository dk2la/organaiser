import Foundation
import Observation

/// Quick entry without any UI: a panel over any screen to write or dictate a Note, and in the Calendar an Event.
/// Saving needs no AI and no network. The user stays where they are.
@MainActor
@Observable
public final class QuickEntryModel {
    /// What Return creates.
    public enum Purpose: Hashable, Sendable {
        case note
        case event
    }

    public private(set) var isOpen = false
    public private(set) var purpose = Purpose.note
    /// Why nothing was saved or recorded, shown in the panel.
    public private(set) var problem: String?
    private var written: QuickEntryText
    /// The Project the user was looking at when the panel opened: a new Note belongs to it.
    @ObservationIgnored private var projectID: Project.ID?
    /// The dictation that goes on in the panel; a finished one settles its last words on its own.
    private var dictation: Dictation?
    /// The one that waits for the microphone.
    private var starting: Dictation?
    /// Whether the user holds the button of the iPhone: it records until they let go.
    public private(set) var isHeld = false

    @ObservationIgnored private let tools: QuickEntryTools
    @ObservationIgnored private unowned let actions: TaskActionsModel
    @ObservationIgnored private var work: _Concurrency.Task<Void, Never>?

    init(actions: TaskActionsModel, tools: QuickEntryTools) {
        self.actions = actions
        self.tools = tools
        written = QuickEntryText(tools.unfinished.load())
    }

    public var commands: CommandLayer { actions.tracker.commands }

    // MARK: Opening and closing

    /// Opens the panel with the text that was left in it.
    /// - Parameter fixed: what it creates, wherever the user is; without it that depends on the screen.
    func open(dictating: Bool = false, for fixed: Purpose? = nil) {
        if isOpen {
            if let fixed { purpose = fixed }
        } else {
            guard actions.clearForOverlay() else { return }
            let isInCalendar = actions.navigator.selectedArea == .calendar && actions.navigator.path.isEmpty
            purpose = fixed ?? (isInCalendar ? .event : .note)
            projectID = actions.openProject
            problem = nil
            isOpen = true
        }
        if dictating { startDictation() }
    }

    /// The hotkey that works in every app, and the menu bar icon: opens the panel for a Note and listens. While it
    /// listens they save what was said, so a dictation is one press to start and one to finish.
    public func toggleDictation() {
        if isListening { save() } else { open(dictating: true, for: .note) }
    }

    /// Escape or a click beside the panel. The text stays for the next time; what was dictated is saved as a Note.
    public func close() {
        guard isOpen else { return }
        if isListening { return save(as: .note) }
        isHeld = false
        endDictation()
        isOpen = false
    }

    // MARK: Writing

    /// What the panel shows. While the user speaks it is what was written before with their words after it, and
    /// cannot be edited.
    public var text: String {
        get { isListening ? DictationText.joining(written.text, heard, with: " ") : written.text }
        set {
            guard !isListening else { return }
            if newValue != written.text { problem = nil }
            written.text = newValue
            keepUnfinished()
        }
    }

    private func keepUnfinished() { tools.unfinished.save(written.text) }

    /// What Return would create in the Calendar, in words.
    public var eventSummary: String? {
        guard isOpen, purpose == .event else { return nil }
        let text = text.trimmed
        return text.isEmpty ? nil : event(in: text).summary
    }

    private func event(in text: String) -> QuickEvent {
        QuickEvent(text, now: commands.clock.now, timeZone: commands.timeZone, locale: commands.locale)
    }

    // MARK: Dictating

    public var canDictate: Bool { tools.recorder != nil && tools.transcriber != nil }
    public var isListening: Bool { dictation?.isRecording ?? false }
    /// Whether it is about to listen: the microphone is being asked for or switched on.
    public var isStarting: Bool { starting != nil && starting === dictation && !isListening }
    /// Whether the user turned microphone access off: the panel offers a way to the system setting.
    public var isMicrophoneDenied: Bool { problem != nil && dictation?.isMicrophoneDenied == true }
    /// Whether there is no network for the dictation that goes on: its words come later.
    public var isOffline: Bool { dictation?.isOffline ?? false }
    private var heard: String { dictation?.transcript.text ?? "" }

    /// Speak: records after what is written until the user ends it.
    public func startDictation() {
        guard isOpen, !isListening, canDictate else { return }
        problem = nil
        let dictation = Dictation(recorder: tools.recorder, transcriber: tools.transcriber)
        dictation.onFailure = { [weak self, weak dictation] error in
            guard let self, let dictation, self.dictation === dictation else { return }
            keepHeard(dictation.transcript.text)
            problem = error.localizedDescription
        }
        self.dictation = dictation
        starting = dictation
        let isHeld = isHeld
        enqueue { [self] in
            defer { if starting === dictation { starting = nil } }
            guard isOpen, self.dictation === dictation else { return }
            let error = await dictation.start()
            if isOpen, self.dictation === dictation {
                // The panel has a button that leads to the settings.
                problem = error == .microphoneDenied ? Self.microphoneDeniedMessage : error?.localizedDescription
                // The user let go meanwhile, as when the system asked for the microphone: it listens only while they
                // hold. The panel stays, to write or to speak without holding.
                guard isHeld, !self.isHeld, error == nil else { return }
                self.dictation = nil
            }
            _ = await dictation.stop()  // Also when the panel was closed while the system asked.
        }
    }

    /// Ends the dictation and leaves its words in the panel, to go on by hand.
    public func stopDictation() {
        guard isListening, let dictation else { return }
        enqueue { [self] in
            let outcome = await dictation.stop()
            guard self.dictation === dictation else { return }
            switch outcome {
            case .heard(let text): keepHeard(text)
            case .offline(let audio): await saveOffline(audio, after: take())
            case .nothing: problem = Self.nothingHeardMessage
            case nil: break  // `onFailure` told why.
            }
        }
    }

    // MARK: Dictating on the iPhone

    /// Holding the button: records a Note until `letGo()`.
    func hold() {
        guard !isListening else { return }
        isHeld = true
        open(dictating: true, for: .note)
        if !isOpen { isHeld = false }
    }

    /// Letting go saves what was said. When nothing was recorded yet, the panel stays.
    func letGo() {
        guard isHeld else { return }
        if isListening { save() } else { isHeld = false }
    }

    /// Records a Note until the user ends it, wherever they are. A dictation that goes on is not disturbed.
    func dictateNote() {
        if !isListening { open(dictating: true, for: .note) }
    }

    /// The app goes to the background, where the iPhone does not let it listen: what was said is saved as if the user
    /// had ended it. Returns when that is done.
    public func leaveApp() async {
        if isListening { save() } else if isStarting { close() }
        await work?.value
    }

    private func keepHeard(_ words: String) {
        endDictation()
        written.add(words)
        keepUnfinished()
    }

    private func endDictation() {
        if dictation?.isRecording != true { dictation = nil }
    }

    // MARK: Saving

    /// Return, or with `finds` ⌘Return: a Note is saved, Tasks and Events are looked for in it, and it is shown.
    /// Nothing written just closes the panel.
    public func save(finds: Bool = false) {
        guard isOpen else { return }
        let isDictated = isListening || written.words != nil
        let shows = finds || isDictated && tools.showsDictations
        save(as: finds ? .note : purpose, shows: shows)
    }

    private func save(as purpose: Purpose, shows: Bool = false) {
        let spoken = isListening ? dictation : nil
        let wasHeld = isHeld
        dictation = nil
        isHeld = false
        let text = take()
        isOpen = false
        if let spoken {
            actions.toasts.show("Saving the dictation…")
            enqueue { [self] in await save(spoken, after: text, as: purpose, shows: shows, onlyWithWords: wasHeld) }
        } else if !text.text.trimmed.isEmpty {
            enqueue { [self] in
                switch purpose {
                case .note: await saveNote(text, shows: shows)
                case .event: await saveEvent(text)
                }
            }
        }
    }

    /// Takes the written text out of the panel. It is kept on the device until it is saved.
    private func take() -> QuickEntryText {
        defer { written = QuickEntryText() }
        return written
    }

    /// - Parameter onlyWithWords: when nothing was heard, `text` is not saved but left for the next time. The button of
    ///   the iPhone is easily held by accident.
    private func save(
        _ dictation: Dictation, after text: QuickEntryText, as purpose: Purpose, shows: Bool, onlyWithWords: Bool
    ) async {
        var failure: String?
        dictation.onFailure = { failure = $0.localizedDescription }
        let outcome = await dictation.stop() ?? dictation.outcome  // Stopped already if ⇧Q was pressed before Return.
        if case .offline(let audio) = outcome { return await saveOffline(audio, after: text) }
        var all = text
        all.add(dictation.transcript.text)
        guard !all.text.trimmed.isEmpty, !onlyWithWords || !dictation.transcript.isEmpty else {
            written.putBack(text)
            keepUnfinished()
            return actions.toasts.show(failure ?? Self.nothingHeardMessage)
        }
        switch purpose {
        case .note: await saveNote(all, shows: shows)
        case .event: await saveEvent(all)
        }
        if let failure { actions.toasts.show("What was heard is saved. \(failure)") }
    }

    /// - Parameter shows: whether to go to the Note and look for Tasks and Events in it, which a dictation always does.
    private func saveNote(_ text: QuickEntryText, shows: Bool) async {
        let (id, entry) = (UUID(), UUID())
        do {
            if let words = text.words {
                _ = try await commands.execute(dictation(text, words, as: id, entry: entry), as: .user)
            } else {
                let command = WriteNote(note: id, text: text.noteText, projectID: projectID, stretch: entry)
                _ = try await commands.execute(command, as: .user)
            }
        } catch {
            return giveBack(text, because: error.localizedDescription)
        }
        keepUnfinished()
        actions.showToast(text.words == nil ? "Note saved" : "Dictation saved as a note", undoing: entry)
        if shows {
            actions.navigator.perform(.findInNote(id))  // It cleans up a dictation first.
        } else if text.words != nil {
            // Not waited for: the AI takes a while, and the next entry must not. A failure is kept with the Note, which
            // offers to try again.
            _Concurrency.Task { [commands] in _ = try? await commands.execute(RetryCapture(capture: id), as: .user) }
        }
    }

    private func dictation(
        _ text: QuickEntryText, _ words: String, as note: Note.ID, entry: ActivityEntry.ID
    ) -> SaveDictation {
        SaveDictation(note: note, text: text.noteText, words: words, projectID: projectID, entryID: entry)
    }

    private func saveEvent(_ text: QuickEntryText) async {
        do {
            let event = try await commands.execute(event(in: text.text).command, as: .user)
            keepUnfinished()
            let entry = await actions.latestEntry { $0.eventChanges.contains { $0.after?.ref == event.ref } }
            if let entry { actions.eventHistory.remember(entry) }
            actions.showToast("Event created", undoing: entry)
            actions.navigator.perform(.showEvent(event))
        } catch {
            giveBack(text, because: error.localizedDescription)
        }
    }

    /// Without a network the Note is there at once, and its text follows.
    private func saveOffline(_ audio: Data, after text: QuickEntryText) async {
        endDictation()
        isOpen = false
        let entry = UUID()
        do {
            let capture = try await CaptureService(commands: commands).queue(audio: audio, of: QueueDictation(
                note: UUID(), text: text.text, projectID: projectID, deviceName: tools.deviceName, entryID: entry))
            keepUnfinished()
            actions.toasts.show("There is no network. The text of the note follows.") { [actions, commands] in
                await actions.undoChange(entry)
                try? await commands.capturePipeline?.audio.deleteAudio(for: capture.id)
            }
        } catch {
            giveBack(text, because: error.localizedDescription)
        }
    }

    /// Nothing was saved: the text is back in the panel, before what was written meanwhile.
    private func giveBack(_ text: QuickEntryText, because reason: String) {
        written.putBack(text)
        keepUnfinished()
        open()
        if isOpen { problem = reason } else { actions.toasts.show(reason) }
    }

    private func enqueue(_ change: @escaping @MainActor () async -> Void) {
        let last = work
        work = _Concurrency.Task {
            await last?.value
            await change()
        }
    }

    /// Waits until what was asked for is done.
    func settle() async { await work?.value }

    static let nothingHeardMessage = "Nothing was heard. Try again a little closer to the microphone."
    private static let microphoneDeniedMessage = "Organaiser may not use the microphone."
}

/// What was said until the app quits is saved. The rest of the text is kept on this device anyway.
extension QuickEntryModel: SavesTypedTexts {
    public var unsavedCommands: [any Command] {
        guard isListening else { return [] }
        var all = written
        all.add(heard)
        return all.words.map { [dictation(all, $0, as: UUID(), entry: UUID())] } ?? []
    }

    public var forgetsKeptText: @Sendable (any Command) -> Void {
        { [unfinished = tools.unfinished] _ in unfinished.save("") }
    }

    public func saveChangedTexts() async {}
    public func saveTexts() async { close() }
}
