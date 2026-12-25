import Foundation
@testable import OrganaiserCore
import Testing

/// Quick entry: what is saved, what stays, and what a dictation leaves. The microphone, the speech service and the
/// LLM are fakes.
@MainActor
struct QuickEntryModelTests {
    private let bed: CaptureTestbed
    private let recorder = FakeAudioRecorder()
    private let store = InMemoryUnfinishedTextStore()
    private let actions: TaskActionsModel
    private var entry: QuickEntryModel { actions.quickEntry }
    private var navigator: AppNavigator { actions.navigator }

    init() {
        let llm = FakeCaptureLLM(replies: [[.createTask(title: "Call Anna")]])
        bed = CaptureTestbed(llm: llm, calendar: InMemoryCalendarStore(
            calendars: [CalendarInfo(id: "home", title: "Home", color: .gray, isWritable: true)],
            defaultCalendarID: "home", timeZone: testTimeZone))
        actions = Self.actions(bed.commands, QuickEntryTools(
            unfinished: store, recorder: recorder, transcriber: bed.transcriber, deviceName: "MacBook"))
        navigator.show(.tracker)
    }

    private static func actions(_ commands: CommandLayer, _ tools: QuickEntryTools) -> TaskActionsModel {
        TaskActionsModel(tracker: TrackerModel(commands: commands), quickEntry: tools)
    }

    private func notes() async throws -> [Note] { try await bed.commands.execute(ListNotes(), as: .user) }

    private func settle() async {
        await entry.settle()
        await actions.settle()
    }

    // MARK: Writing

    @Test func returnSavesTheNoteAndTheUserStays() async throws {
        actions.perform(.quickEntry)
        entry.text = "Garden\nBuy seeds"
        entry.save()
        #expect(!entry.isOpen)
        await settle()
        let note = try #require(try await notes().first)
        #expect(note.title == "Garden" && note.body == "Buy seeds" && note.projectID == nil)
        #expect(navigator.selectedArea == .tracker && navigator.request == nil)
        #expect(actions.notice == "Note saved")
        #expect(await bed.llm.requests.isEmpty)
        actions.perform(.quickEntry)
        #expect(entry.text.isEmpty)
        #expect(store.load().isEmpty)

        actions.closeOverlay()
        #expect(actions.press(.us("z", [.command]), at: 0))
        await settle()
        #expect(try await notes().isEmpty)
    }

    @Test func aLongLineBeginsWithItsFirstClauseAsTheTitle() {
        let text = "Think about the phone, it should show notes and open quickly. And 3.5 more things"
        #expect(DictationText.withTitle(text)
            == "Think about the phone\nIt should show notes and open quickly. And 3.5 more things")
        #expect(DictationText.withTitle("Short, and simple") == "Short, and simple")
        let twoLines = "First line, " + String(repeating: "long ", count: 20) + "\nSecond"
        #expect(DictationText.withTitle(twoLines) == twoLines)
    }

    @Test func aTextThatWasLeftIsThereAgainAlsoAfterARestart() async throws {
        actions.perform(.quickEntry)
        entry.text = "Half a thought"
        actions.closeOverlay()
        actions.perform(.quickEntry)
        #expect(entry.text == "Half a thought")
        let restarted = Self.actions(bed.commands, QuickEntryTools(unfinished: store))
        restarted.perform(.quickEntry)
        #expect(restarted.quickEntry.text == "Half a thought")
        #expect(try await notes().isEmpty)
    }

    @Test func nothingWrittenSavesNothing() async throws {
        actions.perform(.quickEntry)
        entry.text = " \n"
        entry.save()
        await settle()
        #expect(!entry.isOpen)
        #expect(try await notes().isEmpty)
        #expect(actions.notice == nil)
    }

    @Test func inNotesOfAProjectTheNewNoteBelongsToIt() async throws {
        let project = try await bed.commands.execute(CreateProject(name: "Home", key: "HOME"), as: .user)
        navigator.show(.notes)
        navigator.noteProject = project.id
        actions.perform(.quickEntry)
        entry.text = "Paint"
        entry.save()
        await settle()
        #expect(try await notes().first?.projectID == project.id)
    }

    @Test func withCommandTheNoteIsShownAndSearchedForTasks() async throws {
        actions.perform(.quickEntry)
        entry.text = "Call Anna"
        entry.save(finds: true)
        await settle()
        let note = try #require(try await notes().first)
        #expect(navigator.takeShownNote() == note.id)
        try await eventually { await bed.llm.requests.count == 1 }
        #expect(await bed.llm.requests.first?.transcript == "Call Anna")
    }

    // MARK: In the Calendar

    @Test func inTheCalendarReturnCreatesTheEventThatWasRead() async throws {
        let start = CaptureTestbed.now.addingTimeInterval(3_600)
        entry.readEvent = { text in
            QuickEvent(
                CreateEvent(calendarID: nil, title: text.uppercased(), start: start, end: start + 1_800),
                summary: "Today")
        }
        navigator.show(.calendar)
        actions.perform(.quickEntry)
        #expect(entry.eventSummary == nil)
        entry.text = "Call"
        #expect(entry.eventSummary == "Today")
        entry.save()
        await settle()
        let event = try #require(navigator.takeShownEvent())
        #expect(event.title == "CALL" && event.start == start)
        #expect(actions.notice == "Event created")
        #expect(try await notes().isEmpty)

        #expect(actions.press(.us("z", [.command]), at: 0))
        await settle()
        #expect(try await bed.calendar.event(event.ref) == nil)
    }

    @Test func aTextWithoutATimeIsAnAllDayEventToday() async throws {
        navigator.show(.calendar)
        actions.perform(.newEvent)
        entry.text = "Birthday"
        entry.save()
        await settle()
        let event = try #require(navigator.takeShownEvent())
        #expect(event.isAllDay && event.title == "Birthday")
        #expect(Day(containing: event.start, in: testTimeZone) == Day(containing: CaptureTestbed.now, in: testTimeZone))
    }

    @Test func anEventThatCannotBeCreatedLeavesTheTextInThePanel() async throws {
        await bed.calendar.failNextCall(with: CommandError.calendarFailed("Full"))
        navigator.show(.calendar)
        actions.perform(.quickEntry)
        entry.text = "Call"
        entry.save()
        await settle()
        #expect(entry.isOpen)
        #expect(entry.text == "Call")
        #expect(entry.problem != nil)
        entry.text = "Call Anna"
        #expect(entry.problem == nil)
    }

    // MARK: Dictating

    private let chunk = Data(repeating: 0, count: 3_200)

    private func dictate(_ transcriber: FakeSpeechTranscriber, after text: String = "") async {
        bed.transcriber.use(transcriber)
        actions.perform(.quickEntry)
        entry.text = text
        actions.perform(.dictate)
        await entry.settle()
        await recorder.send(chunk)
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

    @Test func theDictateKeyEndsItAndLeavesTheWordsToEdit() async throws {
        await dictate(.hearing("Buy milk"))
        #expect(actions.press(.us("q", [.shift]), at: 0))
        await settle()
        #expect(entry.isOpen && !entry.isListening)
        #expect(entry.text == "Buy milk")
        entry.text += " and bread"
        entry.save()
        await settle()
        #expect(try await notes().map(\.title) == ["Buy milk and bread"])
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

    @Test func nothingHeardSavesNothing() async throws {
        await dictate(FakeSpeechTranscriber())
        entry.save()
        await settle()
        #expect(try await notes().isEmpty)
        #expect(actions.notice == CaptureModel.nothingHeardMessage)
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
        #expect(actions.quickEntry.problem == CaptureModel.microphoneDeniedMessage)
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
        #expect(try await bed.service.captures().isEmpty)  // It is not one of the Capture screen.

        await bed.service.processQueue()
        #expect(try await notes().first?.body == waiting.body)  // Still offline.
        bed.transcriber.use(.hearing("Buy milk"))
        #expect(await bed.service.processQueue().count == 1)
        let note = try #require(try await notes().first)
        #expect(note.title == "Shopping" && note.body == "Buy milk")
        let capture = try #require(try await bed.service.taskProposals(forNote: note.id).first)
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

    @Test func aTextWrittenOverThePlaceholderIsKept() {
        let text = DictationText.placeholder(deviceName: "Mac")
        #expect(DictationText.filled(text, with: "Buy milk") == "Buy milk")
        #expect(DictationText.filled("Mine\n\(text)\nMore", with: "Buy milk") == "Mine\nBuy milk\nMore")
        #expect(DictationText.filled("Mine", with: "Buy milk") == "Mine\nBuy milk")
    }
}

/// Waits until `condition` holds, failing after about a second.
@MainActor
private func eventually(_ condition: @MainActor () async -> Bool, sourceLocation: SourceLocation = #_sourceLocation)
async throws {
    for _ in 0..<200 {
        if await condition() { return }
        try await _Concurrency.Task.sleep(for: .milliseconds(5))
    }
    Issue.record("Condition never held", sourceLocation: sourceLocation)
}
