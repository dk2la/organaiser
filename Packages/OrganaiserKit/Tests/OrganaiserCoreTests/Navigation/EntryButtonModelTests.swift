import Foundation
@testable import OrganaiserCore
import Testing

/// The one button of the iPhone: what a tap and a hold do on each tab, what letting go leaves, and a dictation asked
/// for from outside the app. The microphone, the speech service and the LLM are fakes.
@MainActor
struct EntryButtonModelTests {
    let bed: CaptureTestbed
    let recorder = FakeAudioRecorder()
    private let store = InMemoryUnfinishedTextStore()
    let actions: TaskActionsModel
    let button: EntryButtonModel
    let launcher = Launcher(for: .capture)
    var entry: QuickEntryModel { actions.quickEntry }
    var navigator: AppNavigator { actions.navigator }

    private nonisolated static let tabs: [Area?] = [.calendar, .notes, nil]
    static let chunk = Data(repeating: 0, count: 3_200)

    init() {
        bed = CaptureTestbed(llm: FakeCaptureLLM(replies: [[.createTask(title: "Call Anna")]]))
        actions = Self.actions(bed, store, recorder)
        button = EntryButtonModel(actions: actions, holdTime: .zero)
    }

    private static func actions(
        _ bed: CaptureTestbed, _ store: InMemoryUnfinishedTextStore, _ recorder: any AudioRecorder
    ) -> TaskActionsModel {
        TaskActionsModel(tracker: TrackerModel(commands: bed.commands), quickEntry: QuickEntryTools(
            unfinished: store, recorder: recorder, transcriber: bed.transcriber, deviceName: "an iPhone",
            showsDictations: true))
    }

    func notes() async throws -> [Note] { try await bed.commands.execute(ListNotes(), as: .user) }

    func settle() async {
        await entry.settle()
        await actions.settle()
    }

    /// Holds the button until it records, and speaks.
    func hold(_ transcriber: FakeSpeechTranscriber = .hearing("Buy milk")) async {
        bed.transcriber.use(transcriber)
        button.press()
        await button.settle()
        await entry.settle()
        await recorder.send(Self.chunk)
    }

    // MARK: A tap

    @Test func aTapInTheTrackerStartsANewTask() {
        navigator.show(.tracker)
        #expect(button.tapAction == .newTask)
        button.press()
        button.release()
        #expect(actions.newTask != nil)
        #expect(!entry.isOpen)
    }

    @Test(arguments: tabs) func aTapOnAnotherTabOpensQuickEntry(tab: Area?) {
        navigator.selectedArea = tab
        #expect(button.tapAction == .quickEntry)
        button.press()
        #expect(button.isPressed)
        button.release()
        #expect(!button.isPressed)
        #expect(entry.isOpen && !entry.isStarting && !entry.isListening)
        #expect(entry.purpose == (tab == .calendar ? .event : .note))
        #expect(actions.newTask == nil)
    }

    @Test func aFingerThatLeavesTheButtonDoesNothing() async {
        navigator.show(.notes)
        button.press()
        button.press(isInside: false)
        button.press()
        button.release()
        button.press()
        button.cancel()
        await button.settle()
        #expect(!entry.isOpen)
        #expect(await recorder.startCount == 0)
    }

    // MARK: Holding

    @Test(arguments: tabs + [.tracker]) func holdingRecordsAndLettingGoShowsTheNote(tab: Area?) async throws {
        navigator.selectedArea = tab
        await hold(FakeSpeechTranscriber(perChunk: [.partial("buy")], final: [.committed("Buy milk")]))
        #expect(button.isHeld && entry.isListening && entry.purpose == .note)
        #expect(actions.newTask == nil)
        try await eventually { entry.text == "buy" }

        button.release()
        #expect(!button.isHeld && !entry.isOpen)
        await settle()
        let note = try #require(try await notes().first)
        #expect(note.title == "Buy milk")
        #expect(navigator.selectedArea == .notes)
        #expect(navigator.takeNoteToFindIn() == note.id)  // The Notes screen cleans it up and shows what it finds.
        #expect(actions.notice == "Dictation saved as a note")
        #expect(await !recorder.isRecording)

        #expect(actions.undoToast())
        await settle()
        #expect(try await notes().isEmpty)
    }

    @Test func whenTheSystemTakesTheFingerWhatWasSaidIsSaved() async throws {
        await hold()
        button.cancel()
        await settle()
        #expect(try await notes().map(\.title) == ["Buy milk"])
    }

    @Test func aFingerThatWanderedOffWhileHoldingStillEndsIt() async throws {
        await hold()
        button.press(isInside: false)
        #expect(entry.isListening)
        button.release()
        await settle()
        #expect(try await notes().map(\.title) == ["Buy milk"])
    }

    @Test func lettingGoBeforeItListensLeavesThePanelAndRecordsNothing() async throws {
        let asking = AskingRecorder()
        let actions = Self.actions(bed, store, asking)
        let button = EntryButtonModel(actions: actions, holdTime: .zero)
        button.press()
        await button.settle()
        await asking.waitUntilAsked()
        #expect(actions.quickEntry.isStarting)
        button.cancel()  // The question of the system covers the button.
        await asking.answer(true)
        await actions.quickEntry.settle()
        let entry = actions.quickEntry
        #expect(entry.isOpen && !entry.isListening && !entry.isStarting && entry.problem == nil)
        #expect(await !asking.isRecording)
        #expect(actions.notice == nil)

        entry.startDictation()  // "Speak" goes on without holding.
        await entry.settle()
        #expect(entry.isListening)
    }

    @Test func aDeniedMicrophoneIsSaidInThePanelAlsoAfterLettingGo() async {
        let actions = Self.actions(bed, store, FakeAudioRecorder(permission: false))
        let button = EntryButtonModel(actions: actions, holdTime: .zero)
        button.press()
        await button.settle()
        button.release()
        await actions.quickEntry.settle()
        #expect(actions.quickEntry.isOpen && actions.quickEntry.isMicrophoneDenied)
        #expect(!actions.quickEntry.isHeld)
    }

    @Test func holdingWithoutAWordKeepsTheTextThatWasLeft() async throws {
        navigator.show(.notes)
        button.tap()
        entry.text = "Half a thought"
        entry.close()
        await hold(FakeSpeechTranscriber())
        button.release()
        await settle()
        #expect(try await notes().isEmpty)
        #expect(actions.notice == QuickEntryModel.nothingHeardMessage)
        #expect(store.load() == "Half a thought")
        button.tap()
        #expect(entry.text == "Half a thought")
    }

    @Test func whatWasHeardBeforeAFailureStaysInThePanel() async throws {
        await hold(FakeSpeechTranscriber(
            perChunk: [.committed("Buy milk")], failure: .service(kind: "x", message: "Boom"), failAfterChunks: 1))
        try await eventually { !entry.isListening }
        button.release()
        await settle()
        #expect(entry.isOpen && !entry.isHeld)
        #expect(entry.text == "Buy milk" && entry.problem == "Speech recognition failed: Boom.")
        #expect(try await notes().isEmpty)
    }

    @Test func withoutANetworkLettingGoSavesTheNoteForLater() async throws {
        navigator.show(.calendar)
        await hold(.offline)
        try await eventually { entry.isOffline }
        button.release()
        await settle()
        #expect(try await notes().count == 1)
        #expect(actions.notice == "There is no network. The text of the note follows.")
        #expect(navigator.selectedArea == .calendar)
    }
}

/// A microphone the system asks the user about, until the test answers.
private actor AskingRecorder: AudioRecorder {
    private let recorder = FakeAudioRecorder()
    private var question: CheckedContinuation<Bool, Never>?
    private var isAllowed = false

    var isRecording: Bool { get async { await recorder.isRecording } }

    func requestPermission() async -> Bool {
        if isAllowed { return true }
        return await withCheckedContinuation { question = $0 }
    }

    func waitUntilAsked() async {
        while question == nil { await _Concurrency.Task.yield() }
    }

    func answer(_ isAllowed: Bool) {
        self.isAllowed = isAllowed
        question?.resume(returning: isAllowed)
        question = nil
    }

    func start() async throws -> AsyncThrowingStream<Data, Error> { try await recorder.start() }
    func stop() async { await recorder.stop() }
}
