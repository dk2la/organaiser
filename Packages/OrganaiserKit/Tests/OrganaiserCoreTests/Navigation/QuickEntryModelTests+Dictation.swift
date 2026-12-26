import Foundation
@testable import OrganaiserCore
import Testing

/// Dictating in quick entry.
extension QuickEntryModelTests {
    private static let cleaned = LLMToolCall.call("write_down", ["title": "Milk", "text": "Buy milk."])

    /// The dictation of a Note as it is stored.
    private func dictated(_ note: Note) async throws -> Capture? {
        try await bed.commands.execute(GetDictation(note: note.id), as: .user)?.capture
    }

    private static let chunk = Data(repeating: 0, count: 3_200)

    private func dictate(_ transcriber: FakeSpeechTranscriber, after text: String = "") async {
        bed.transcriber.use(transcriber)
        actions.perform(.quickEntry)
        entry.text = text
        actions.perform(.dictate)
        await entry.settle()
        await recorder.send(Self.chunk)
    }

    @Test func theWordsAppearAfterTheTextAndReturnSavesThemAll() async throws {
        await dictate(
            FakeSpeechTranscriber(perChunk: [.partial("buy")], final: [.committed("buy milk")]), after: "Today")
        #expect(entry.isListening)
        try await eventually { entry.text == "Today buy" }
        entry.text = "Typed over it"
        #expect(entry.text == "Today buy")

        #expect(actions.press(.us(.return), at: 0))
        #expect(!entry.isOpen)
        await settle()
        #expect(try await notes().map(\.title) == ["Today buy milk"])
        #expect(actions.notice == "Dictation saved as a note")
        #expect(await !recorder.isRecording)
        try await eventually { await bed.llm.requests.count == 1 }
        #expect(navigator.request == nil)
    }

    /// The hotkey that works in every app: one press to start, one to finish.
    @Test func theHotkeyListensAndPressedAgainSavesANote() async throws {
        navigator.show(.calendar)
        bed.transcriber.use(.hearing("Buy milk"))
        entry.toggleDictation()
        await entry.settle()
        #expect(entry.isOpen && entry.isListening && entry.purpose == .note)
        await recorder.send(Self.chunk)

        entry.toggleDictation()
        #expect(!entry.isOpen)
        await settle()
        #expect(try await notes().map(\.title) == ["Buy milk"])
        #expect(actions.notice == "Dictation saved as a note")
        #expect(navigator.selectedArea == .calendar && navigator.request == nil)
    }

    @Test func theHotkeyGoesOnInAPanelThatIsOpen() async throws {
        actions.perform(.quickEntry)
        entry.text = "Shopping"
        bed.transcriber.use(FakeSpeechTranscriber(perChunk: [.partial("milk")]))
        entry.toggleDictation()
        await entry.settle()
        await recorder.send(Self.chunk)
        try await eventually { entry.text == "Shopping milk" }
    }

    @Test func theDictateKeyEndsItAndLeavesTheWordsToEdit() async throws {
        await dictate(.hearing("Buy milk"))
        #expect(actions.press(.us("q", [.shift]), at: 0))
        await settle()
        #expect(entry.isOpen && !entry.isListening)
        #expect(entry.text == "Buy milk")
        entry.text += " and bread"
        entry.save()
        await settle()
        let note = try #require(try await notes().first)
        #expect(note.title == "Buy milk and bread")
        try await eventually { try await dictated(note)?.status == .processed }
        #expect(try await dictated(note)?.transcript == "Buy milk")
        #expect(try await notes().map(\.title) == ["Buy milk and bread"])  // As the user wrote it.
        #expect(await bed.llm.cleaningRequests.isEmpty)
    }

    @Test func wordsLeftInThePanelAndSavedAreStillADictation() async throws {
        await bed.llm.clean(with: .success([Self.cleaned]))
        await dictate(.hearing("um buy milk"))
        #expect(actions.press(.us("q", [.shift]), at: 0))
        await settle()
        entry.save()
        await settle()
        try await eventually { try await notes().first?.title == "Milk" }
        #expect(try await notes().first?.body == "Buy milk.")
    }

    @Test func undoTakesAwayADictationThatWasCleanedUpMeanwhile() async throws {
        await bed.llm.clean(with: .success([Self.cleaned]))
        await dictate(.hearing("um buy milk"))
        entry.save()
        await settle()
        try await eventually { try await notes().first?.title == "Milk" }
        #expect(actions.undoToast())
        await settle()
        #expect(try await notes().isEmpty)
    }

    @Test func whatIsSaidWhenTheAppQuitsIsSaved() async throws {
        await dictate(FakeSpeechTranscriber(perChunk: [.partial("buy milk")]), after: "Today")
        try await eventually { entry.text == "Today buy milk" }
        await entry.savingBeforeQuitting?()
        let note = try #require(try await notes().first)
        #expect(note.title == "Today buy milk")
        #expect(try await dictated(note)?.transcript == "buy milk")
        #expect(store.load().isEmpty)
    }

    @Test func aTypedTextIsKeptAndNotSavedWhenTheAppQuits() {
        actions.perform(.quickEntry)
        entry.text = "Half a thought"
        #expect(entry.savingBeforeQuitting == nil)
        #expect(store.load() == "Half a thought")
    }

    @Test func returnRightAfterTheDictateKeyLosesNoWord() async throws {
        await dictate(.hearing("Buy milk"))
        #expect(actions.press(.us("q", [.shift]), at: 0))
        #expect(actions.press(.us(.return), at: 0.1))
        await settle()
        #expect(try await notes().map(\.title) == ["Buy milk"])
    }

    @Test func closingThePanelSavesWhatWasSaidAlsoInTheCalendar() async throws {
        navigator.show(.calendar)
        await dictate(.hearing("Buy milk"))
        #expect(actions.press(.us(.escape), at: 0))
        #expect(!entry.isOpen)
        await settle()
        #expect(try await notes().map(\.title) == ["Buy milk"])
        #expect(navigator.takeShownEvent() == nil)
    }

    @Test func escapeOverTheNotesSavesWhatWasSaid() async throws {
        let screen = NoteActions(
            notes: NoteListModel(commands: bed.commands, keepsNoteOpen: true, pause: .seconds(600)), actions: actions)
        actions.screen = screen
        navigator.show(.notes)
        await dictate(.hearing("Buy milk"))
        #expect(actions.press(.us(.escape), at: 0))
        #expect(!entry.isOpen)
        await settle()
        #expect(try await notes().map(\.title) == ["Buy milk"])
    }

    @Test func nothingHeardSavesNothing() async throws {
        await dictate(FakeSpeechTranscriber())
        entry.save()
        await settle()
        #expect(try await notes().isEmpty)
        #expect(actions.notice == QuickEntryModel.nothingHeardMessage)
    }

    @Test func wordsHeardBeforeAFailureStay() async throws {
        await dictate(FakeSpeechTranscriber(
            perChunk: [.committed("Buy milk")], failure: .service(kind: "x", message: "Boom"), failAfterChunks: 1))
        try await eventually { !entry.isListening }
        #expect(entry.text == "Buy milk")
        #expect(entry.problem == "Speech recognition failed: Boom.")
        #expect(entry.isOpen)
    }

    @Test func aDeniedMicrophoneIsSaidInThePanelAndTheTextGoesOn() async throws {
        let actions = Self.actions(bed.commands, QuickEntryTools(
            recorder: FakeAudioRecorder(permission: false), transcriber: FakeSpeechTranscriber()))
        actions.perform(.dictate)
        await actions.quickEntry.settle()
        #expect(actions.quickEntry.isMicrophoneDenied)
        #expect(actions.quickEntry.problem == "Organaiser may not use the microphone.")  // A button does the rest.
        actions.quickEntry.text = "Typed"
        #expect(actions.quickEntry.problem == nil)
    }

    @Test func withoutAMicrophoneThereIsNoDictation() {
        let actions = Self.actions(bed.commands, QuickEntryTools())
        #expect(!actions.offers(.dictate))
        actions.perform(.dictate)
        #expect(actions.quickEntry.isOpen && !actions.quickEntry.isListening)
    }

    // MARK: Without a network

    @Test func withoutANetworkTheNoteIsThereAtOnceAndGetsItsTextLater() async throws {
        await dictate(.offline, after: "Shopping")
        try await eventually { entry.isOffline }
        entry.save()
        await settle()
        let waiting = try #require(try await notes().first)
        #expect(waiting.title == "Shopping")
        #expect(waiting.body == "The text of this dictation follows. Its audio is on MacBook.")
        #expect(try await bed.service.captures().isEmpty)  // It names its Note.

        await bed.service.processQueue()
        #expect(try await notes().first?.body == waiting.body)  // Still offline.
        bed.transcriber.use(.hearing("Buy milk"))
        #expect(await bed.service.processQueue().count == 1)
        let note = try #require(try await notes().first)
        #expect(note.title == "Shopping" && note.body == "Buy milk")
        let capture = try #require(try await bed.service.proposals(inNote: note.id).first)
        #expect(capture.transcript == "Buy milk")
        #expect(capture.proposals.map(\.title) == ["Call Anna"])
        #expect(try await bed.audio.audio(for: capture.id) == nil)
    }

    @Test func undoingADictationWithoutANetworkLeavesNothing() async throws {
        await dictate(.offline)
        try await eventually { entry.isOffline }
        #expect(actions.press(.us("q", [.shift]), at: 0))
        await settle()
        #expect(!entry.isOpen)
        #expect(try await notes().count == 1)
        #expect(actions.undoToast())
        await settle()
        #expect(try await notes().isEmpty)
        bed.transcriber.use(.hearing("Buy milk"))
        #expect(await bed.service.processQueue().isEmpty)
    }
}

/// Waits until `condition` holds, failing after about a second.
@MainActor
private func eventually(
    _ condition: @MainActor () async throws -> Bool, sourceLocation: SourceLocation = #_sourceLocation
) async throws {
    for _ in 0..<200 {
        if try await condition() { return }
        try await _Concurrency.Task.sleep(for: .milliseconds(5))
    }
    Issue.record("Condition never held", sourceLocation: sourceLocation)
}
