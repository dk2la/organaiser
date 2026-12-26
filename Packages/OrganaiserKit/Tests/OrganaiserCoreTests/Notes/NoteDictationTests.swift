import Foundation
@testable import OrganaiserCore
import Testing

/// A dictated Note on the Notes screen: AI cleans up its text, and the words stay as they were said beside it. The LLM
/// and the speech service are fakes.
@MainActor
struct NoteDictationTests {
    private static let words = "um buy buy milk and call Anna"
    private static let cleaned = LLMToolCall.call(
        "write_down", ["title": "Milk and Anna", "text": "Buy milk and call Anna."])
    private let bed = NotesTestbed()

    private var llm: FakeCaptureLLM { bed.capture.llm }
    private var page: NotePageModel? { bed.notes.page }

    /// Keeps a dictated Note and opens it, before AI has seen it.
    @discardableResult
    private func dictate(_ words: String = words, after written: String = "") async throws -> Note.ID {
        let id = UUID()
        _ = try await bed.commands.execute(
            SaveDictation(
                note: id, text: DictationText.text(words, after: written), words: words, projectID: nil,
                entryID: UUID()),
            as: .user)
        await bed.refresh()
        bed.notes.open(id)
        await bed.settle()
        return id
    }

    private func finish(_ id: Note.ID) async {
        _ = try? await bed.commands.execute(RetryCapture(capture: id), as: .user)
        await bed.settle()
    }

    private func actionsInPalette() -> [String] {
        bed.actions.perform(.commandPalette)
        defer { bed.palette.close() }
        return bed.palette.sections.first?.entries.map(\.title) ?? []
    }

    // MARK: Cleaning up

    @Test func theWordsAreThereAtOnceAndTheCleanedTextTakesTheirPlace() async throws {
        await llm.clean(with: .success([Self.cleaned]))
        await llm.reply(with: [.createTask(title: "Buy milk")])
        let id = try await dictate()
        #expect(page?.text == Self.words)
        #expect(page?.dictation.isCleaning == true)

        await finish(id)
        #expect(page?.text == "Milk and Anna\nBuy milk and call Anna.")
        #expect(page?.dictation.isCleaning == false && page?.dictation.problem == nil)
        #expect(page?.dictation.transcript == Self.words)
        #expect(page?.found.rows.map(\.title) == ["Buy milk"])
        let request = try #require(await llm.cleaningRequests.first)
        #expect(request.transcript == Self.words)
        #expect(await llm.requests.count == 1)
    }

    @Test func whatWasTypedBeforeTheWordsStays() async throws {
        await llm.clean(with: .success([Self.cleaned]))
        await finish(try await dictate(after: "Shopping\n- bread\n"))
        #expect(page?.text == "Shopping\n- bread\nBuy milk and call Anna.")
    }

    @Test func aNoteThatWasEditedMeanwhileIsLeftAlone() async throws {
        let id = try await dictate()
        await llm.clean(with: .success([Self.cleaned])) { [commands = bed.commands] in
            _ = try? await commands.execute(
                WriteNote(note: id, text: Self.words + " today", projectID: nil, stretch: UUID()), as: .user)
        }
        await finish(id)
        #expect(page?.text == Self.words + " today")
        #expect(page?.dictation.transcript == Self.words)
        #expect(page?.dictation.isCleaning == false && page?.dictation.problem == nil)
    }

    @Test func whatIsBeingTypedWinsOverTheCleanedText() async throws {
        await llm.clean(with: .success([Self.cleaned]))
        let id = try await dictate()
        page?.beginWriting()
        page?.type(Self.words + " today")
        await finish(id)
        #expect(page?.text == Self.words + " today")
        await page?.endWriting()
        #expect(page?.text == Self.words + " today")
        #expect(try await bed.commands.execute(GetNote(note: id), as: .user).note.title == Self.words + " today")
    }

    @Test func aNoteThatWentToTrashMeanwhileIsLeftAlone() async throws {
        let id = try await dictate()
        await llm.clean(with: .success([Self.cleaned])) { [commands = bed.commands] in
            _ = try? await commands.execute(DeleteNote(note: id), as: .user)
        }
        await finish(id)
        #expect(bed.listed.isEmpty)
        #expect(try await bed.commands.execute(ListTrash(), as: .user).map(\.title) == [Self.words])
    }

    @Test func aFailureKeepsTheWordsSaysWhyAndCanBeTriedAgain() async throws {
        await llm.clean(with: .failure(.http(status: 429, message: nil)))
        let id = try await dictate()
        await finish(id)
        #expect(page?.text == Self.words)
        #expect(page?.dictation.problem?.message == """
            Not cleaned up. OpenRouter is rate limiting requests. Try again in a moment.
            """)
        #expect(page?.dictation.problem?.fix == .tryAgain)

        await llm.clean(with: .success([Self.cleaned]))
        #expect(actionsInPalette().contains("Clean Up Text"))
        bed.screen.finishDictation()
        await bed.settle()
        #expect(page?.text == "Milk and Anna\nBuy milk and call Anna.")
        #expect(page?.dictation.problem == nil)
        #expect(!actionsInPalette().contains("Clean Up Text"))
    }

    @Test func withoutAKeyTheProblemLeadsToTheSettings() async throws {
        await llm.clean(with: .failure(.missingAPIKey))
        await llm.failNextCall(with: .missingAPIKey)
        await finish(try await dictate())
        #expect(page?.text == Self.words)
        #expect(page?.dictation.problem?.fix == .openSettings)
        #expect(page?.dictation.canCleanUp == true)
    }

    @Test func onceTheUserChangedTheWordsThereIsNothingToCleanUp() async throws {
        await llm.clean(with: .failure(.missingAPIKey))
        await finish(try await dictate())
        page?.type("My own text")
        await page?.saveTexts()
        await bed.settle()
        #expect(page?.dictation.problem == nil && page?.dictation.canCleanUp == false)
        bed.screen.finishDictation()
        await bed.settle()
        #expect(page?.text == "My own text")
        #expect(await llm.cleaningRequests.count == 1)
    }

    @Test func findingTasksFinishesADictationFirst() async throws {
        await llm.clean(with: .success([Self.cleaned]))
        await llm.reply(with: [.createTask(title: "Buy milk")])
        try await dictate()
        await bed.press(.us(.return, [.command]))
        #expect(page?.text == "Milk and Anna\nBuy milk and call Anna.")
        #expect(page?.found.isActive == true && page?.found.rows.count == 1)
        #expect(await llm.requests.count == 1)
    }

    @Test func aDictationThatWasLeftWhenTheAppQuitIsFinishedLater() async throws {
        await llm.clean(with: .success([Self.cleaned]))
        try await dictate()
        await bed.capture.service.processQueue()
        #expect(await llm.cleaningRequests.isEmpty)  // It may be at work still.
        bed.capture.clock.advance(by: 600)
        await bed.capture.service.processQueue()
        await bed.settle()
        #expect(page?.text == "Milk and Anna\nBuy milk and call Anna.")
    }

    // MARK: The transcript

    @Test func thePaletteShowsTheTranscriptOfADictatedNoteAndEscapeHidesIt() async throws {
        await llm.clean(with: .success([Self.cleaned]))
        await finish(try await dictate())
        #expect(actionsInPalette() == [
            "Move to Project…", "Find Tasks and Events", "Show Transcript", "Move to Trash"
        ])
        bed.actions.perform(.commandPalette)
        try await bed.choose("Show Transcript")
        #expect(page?.dictation.isShowingTranscript == true)
        #expect(page?.dictation.transcript == Self.words)
        await bed.press(.us(.escape))
        #expect(page?.dictation.isShowingTranscript == false)
    }

    @Test func aTypedNoteHasNoTranscript() async throws {
        try await bed.write("Typed")
        #expect(actionsInPalette() == ["Move to Project…", "Find Tasks and Events", "Move to Trash"])
        bed.actions.perform(.showTranscript)
        #expect(page?.dictation.isShowingTranscript == false)
    }

    @Test func severalMarkedNotesHaveNoTranscript() async throws {
        try await bed.write("Typed")
        try await dictate()
        await bed.press(.us("x"))
        #expect(!actionsInPalette().contains("Show Transcript"))
    }

    // MARK: Without a network

    private func dictateOffline(on device: String = "MacBook") async throws {
        bed.capture.transcriber.use(.offline)
        _ = try await bed.capture.service.queue(audio: Data(count: 6_400), of: QueueDictation(
            note: UUID(), text: "", projectID: nil, deviceName: device, entryID: UUID()))
        await bed.settle()
    }

    @Test func aNoteWithoutItsTextYetSaysSoAndHasNothingToShow() async throws {
        try await dictateOffline()
        #expect(page?.text == "Dictation\nThe text of this dictation follows. Its audio is on MacBook.")
        #expect(page?.dictation.transcript == nil && page?.dictation.isCleaning == false)
        #expect(!actionsInPalette().contains("Show Transcript"))
    }

    @Test func itsTextArrivesCleanedUpWhenTheNetworkIsBack() async throws {
        await llm.clean(with: .success([Self.cleaned]))
        try await dictateOffline()
        bed.capture.transcriber.use(.hearing(Self.words))
        await bed.capture.service.processQueue()
        await bed.settle()
        #expect(page?.text == "Milk and Anna\nBuy milk and call Anna.")
        #expect(page?.dictation.transcript == Self.words)
    }

    @Test func audioThatCouldNotBeWrittenDownCanBeTriedAgain() async throws {
        await llm.clean(with: .success([Self.cleaned]))
        try await dictateOffline()
        bed.capture.transcriber.use(FakeSpeechTranscriber(failure: .missingAPIKey))
        await bed.capture.service.processQueue()
        await bed.settle()
        #expect(page?.dictation.problem?.message == """
            Not written down. There is no ElevenLabs API key. Add yours in Settings.
            """)
        #expect(page?.dictation.problem?.fix == .openSettings)

        bed.capture.transcriber.use(.hearing(Self.words))
        await page?.finishDictation()
        await bed.settle()
        #expect(page?.text == "Milk and Anna\nBuy milk and call Anna.")
        #expect(page?.dictation.problem == nil)
    }

    // MARK: Undo and the Activity log

    @Test func theActivityLogTellsOneNoteAndUndoTakesAllOfItAway() async throws {
        await llm.clean(with: .success([Self.cleaned]))
        await finish(try await dictate())
        let entries = try await bed.commands.execute(ListActivityLog(), as: .user)
        let entry = try #require(entries.first)
        #expect(entries.count == 1)
        #expect(entry.summary.contains("Milk and Anna") && !entry.summary.contains("Dictation"))
        _ = try await bed.commands.execute(UndoChange(entryID: entry.id), as: .user)
        await bed.settle()
        #expect(bed.listed.isEmpty)
        #expect(try await bed.commands.execute(ListCaptures(), as: .user).isEmpty)
    }
}
