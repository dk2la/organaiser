import Foundation
@testable import OrganaiserCore
import Testing

/// The panel over other apps: from the hotkey to the Tasks and Events that are added in it. The microphone, the speech
/// service and the LLM are fakes.
@MainActor
struct DictationPanelModelTests {
    let bed: CaptureTestbed
    let recorder = FakeAudioRecorder()
    let store = InMemoryUnfinishedTextStore()
    let actions: TaskActionsModel
    var panel: DictationPanelModel { actions.dictationPanel }

    static let chunk = Data(repeating: 0, count: 3_200)

    init() {
        bed = CaptureTestbed(llm: FakeCaptureLLM(), calendar: InMemoryCalendarStore(
            calendars: [CalendarInfo(id: "home", title: "Home", color: .gray, isWritable: true)],
            defaultCalendarID: "home", timeZone: testTimeZone))
        actions = TaskActionsModel(
            tracker: TrackerModel(commands: bed.commands),
            quickEntry: QuickEntryTools(
                unfinished: store, recorder: recorder, transcriber: bed.transcriber, deviceName: "MacBook"))
    }

    func notes() async throws -> [Note] { try await bed.commands.execute(ListNotes(), as: .user) }

    /// Opens the panel with the hotkey and says something.
    func speak(_ transcriber: FakeSpeechTranscriber) async {
        bed.transcriber.use(transcriber)
        panel.toggle()
        await panel.settle()
        await recorder.send(Self.chunk)
    }

    /// Dictates a Note in which these Tasks are found, and waits for the result.
    func dictate(_ words: String, finding titles: String...) async {
        await bed.llm.clean(with: .success([.writeDown(words)]))
        await bed.llm.reply(with: titles.map { .createTask(title: $0) })
        await speak(.hearing(words))
        panel.toggle()
        await panel.settleAll()
    }

    // MARK: Listening and saving

    @Test func theHotkeyStartsAndPressedAgainSavesANote() async throws {
        await bed.llm.clean(with: .success([.writeDown("Buy milk")]))
        await bed.llm.reply(with: [.createTask(title: "Buy milk")])
        await speak(FakeSpeechTranscriber(perChunk: [.partial("um buy")], final: [.committed("um buy milk")]))
        #expect(panel.stage == .listening && panel.isListening)
        try await eventually { panel.words == "um buy" }

        panel.toggle()
        #expect(panel.stage == .saving && panel.words == "um buy")
        await panel.settle()
        #expect(panel.words == "um buy milk")
        #expect(try await notes().count == 1)
        await panel.settleAll()
        #expect(panel.stage == .result)
        #expect(panel.page?.text == "Buy milk")
        #expect(panel.page?.found.rows.map(\.title) == ["Buy milk"])
        #expect(!panel.isDone && panel.late.pages.isEmpty)
        #expect(await !recorder.isRecording)
        #expect(actions.overlay == nil && actions.navigator.request == nil)  // The main window stays as it was.
    }

    @Test func returnSavesToo() async throws {
        await speak(.hearing("Buy milk"))
        #expect(panel.press(.us(.return)))
        #expect(panel.stage == .saving)
        await panel.settle()
        #expect(try await notes().map(\.title) == ["Buy milk"])
    }

    @Test func escapeWhileListeningClosesAndSaves() async throws {
        await speak(.hearing("Buy milk"))
        #expect(panel.press(.us(.escape)))
        #expect(panel.stage == nil)
        await panel.settle()
        #expect(try await notes().map(\.title) == ["Buy milk"])
        #expect(panel.stage == nil)
    }

    @Test func nothingHeardIsSaidAndReturnTriesAgain() async throws {
        await speak(FakeSpeechTranscriber())
        panel.toggle()
        await panel.settle()
        #expect(panel.stage == .failed && panel.problem == QuickEntryModel.nothingHeardMessage)
        #expect(try await notes().isEmpty)
        #expect(panel.press(.us(.return)))
        await panel.settle()
        #expect(panel.isListening && panel.problem == nil)
    }

    @Test func closingBeforeAWordIsSaidLeavesNothing() async throws {
        await speak(FakeSpeechTranscriber())
        panel.close()
        await panel.settleAll()
        #expect(panel.stage == nil && panel.late.pages.isEmpty)
        #expect(try await notes().isEmpty)
    }

    @Test func aDeniedMicrophoneLeadsToTheSetting() async {
        let actions = TaskActionsModel(
            tracker: TrackerModel(commands: bed.commands),
            quickEntry: QuickEntryTools(
                recorder: FakeAudioRecorder(permission: false), transcriber: FakeSpeechTranscriber()))
        let panel = actions.dictationPanel
        var opened = 0
        panel.openMicrophoneSettings = { opened += 1 }
        panel.toggle()
        await panel.settle()
        #expect(panel.stage == .failed && panel.isMicrophoneDenied)
        #expect(panel.problem == "Organaiser may not use the microphone.")
        #expect(panel.press(.us(.return)))
        #expect(opened == 1)
        panel.toggle()  // Allowed now, or not.
        #expect(panel.stage == .listening && !panel.isMicrophoneDenied)
    }

    @Test func aMissingKeyLeadsToTheSettings() async throws {
        var opened = 0
        panel.openVoiceSettings = { opened += 1 }
        await speak(FakeSpeechTranscriber(failure: .missingAPIKey))
        try await eventually { panel.stage == .failed }
        #expect(panel.needsKey)
        #expect(panel.press(.us(.return)))
        #expect(opened == 1 && panel.stage == nil)
    }

    @Test func wordsHeardBeforeAFailureAreSaved() async throws {
        await speak(FakeSpeechTranscriber(
            perChunk: [.committed("Buy milk")], failure: .service(kind: "x", message: "Boom"), failAfterChunks: 1))
        try await eventually { panel.stage != .listening }
        await panel.settleAll()
        #expect(try await notes().map(\.title) == ["Buy milk"])
        #expect(panel.stage == .result)
        #expect(panel.problem == "What was heard is saved. Speech recognition failed: Boom.")
        #expect(!panel.isDone)  // Until the user has read it.
    }

    @Test func whatIsSaidWhenTheAppQuitsIsSaved() async throws {
        await speak(FakeSpeechTranscriber(perChunk: [.partial("buy milk")]))
        try await eventually { panel.words == "buy milk" }
        await panel.savingBeforeQuitting?()
        #expect(try await notes().count == 1)
    }
}

// MARK: One microphone

extension DictationPanelModelTests {
    @Test func theHotkeyEndsADictationInTheMainWindow() async throws {
        bed.transcriber.use(.hearing("Buy milk"))
        actions.perform(.dictate)
        await actions.quickEntry.settle()
        await recorder.send(Self.chunk)
        panel.toggle()
        #expect(panel.stage == nil && !actions.quickEntry.isOpen)
        await actions.quickEntry.settle()
        #expect(try await notes().map(\.title) == ["Buy milk"])
    }

    @Test func dictatingInTheMainWindowSavesWhatWasSaidInThePanel() async throws {
        await speak(.hearing("Buy milk"))
        actions.perform(.dictate)
        #expect(panel.stage == nil)
        await actions.quickEntry.settle()
        #expect(actions.quickEntry.isListening)
        #expect(try await notes().map(\.title) == ["Buy milk"])
        #expect(await recorder.startCount == 2)
    }
}

// MARK: The result

extension DictationPanelModelTests {
    @Test func returnAddsOneAndTheNextIsHighlighted() async throws {
        await dictate("Three things", finding: "One", "Two", "Three")
        let found = try #require(panel.page?.found)
        #expect(found.highlightedID == found.rows[0].id)
        #expect(panel.press(.us(.return)))
        await panel.settleAll()
        #expect(found.rows.map(\.isAdded) == [true, false, false])
        #expect(found.highlightedID == found.rows[1].id)
        #expect(panel.press(.us(.downArrow)))
        #expect(found.highlightedID == found.rows[2].id)
        #expect(panel.press(.us("k")))
        #expect(found.highlightedID == found.rows[1].id)
        #expect(try await bed.taskTitles() == ["One"])
    }

    @Test func commandReturnAddsAllAndThePanelIsDone() async throws {
        await dictate("Two things", finding: "One", "Two")
        #expect(panel.press(.us(.return, [.command])))
        await panel.settleAll()
        #expect(try await bed.taskTitles().sorted() == ["One", "Two"])
        #expect(panel.isDone && panel.canUndo && panel.stage == .result)
        #expect(panel.press(.us(.return)))
        #expect(panel.stage == nil)
    }

    @Test func undoTakesBackWhatOneKeyPressAdded() async throws {
        await dictate("Three things", finding: "One", "Two", "Three")
        #expect(panel.press(.us(.return)))
        await panel.settleAll()
        #expect(panel.press(.us(.return, [.command])))
        await panel.settleAll()
        #expect(panel.press(.us("z", [.command])))
        await panel.settleAll()
        #expect(try await bed.taskTitles() == ["One"])
        #expect(panel.page?.found.countLeft == 2 && !panel.isDone)
        #expect(panel.press(.us("z", [.command])))
        await panel.settleAll()
        #expect(try await bed.taskTitles().isEmpty)
        #expect(!panel.canUndo && panel.page?.found.highlightedID != nil)
    }

    @Test func aRowIsChangedBeforeItIsAdded() async throws {
        await dictate("Milk", finding: "Buy milk")
        let found = try #require(panel.page?.found)
        #expect(panel.press(.us("e")))
        #expect(found.editedID == found.rows[0].id)
        #expect(!panel.press(.us(.return), isTyping: true))  // The field saves it.
        #expect(panel.press(.us(.escape)))
        #expect(found.editedID == nil && panel.stage == .result)

        #expect(panel.press(.us("e")))
        guard case .createTask(var task)? = found.draft else { return #expect(Bool(false)) }
        task.title = "Buy oat milk"
        found.draft = .createTask(task)
        #expect(panel.press(.us(.return)))
        await panel.settleAll()
        #expect(found.editedID == nil && found.rows.map(\.title) == ["Buy oat milk"])
        #expect(try await bed.taskTitles().isEmpty)
    }

    @Test func aRowIsDismissedAndThenNothingIsLeft() async throws {
        await dictate("Milk", finding: "Buy milk")
        #expect(panel.press(.us(.delete)))
        await panel.settleAll()
        #expect(panel.page?.found.rows.isEmpty == true && panel.isDone)
        #expect(try await bed.taskTitles().isEmpty)
    }

    @Test func escapeKeepsTheRestUnderTheNote() async throws {
        await dictate("Two things", finding: "One", "Two")
        #expect(panel.press(.us(.return)))
        #expect(panel.press(.us(.escape)))
        #expect(panel.stage == nil)
        await panel.settleAll()
        let note = try #require(try await notes().first)
        let found = NoteFindingsModel(commands: bed.commands, noteID: note.id)
        await found.refresh()
        #expect(found.rows.map(\.isAdded) == [true, false])
        #expect(panel.late.pages.isEmpty)  // The user has seen it.
    }

    @Test func withNothingToAddItIsDoneAtOnce() async {
        await dictate("Just a thought")
        #expect(panel.stage == .result && panel.isDone && !panel.canUndo)
    }

    @Test func itStaysWhenAICouldNotHelp() async throws {
        await bed.llm.clean(with: .failure(.http(status: 500, message: nil)))
        await bed.llm.failNextCall(with: .http(status: 500, message: nil))
        await speak(.hearing("Buy milk"))
        panel.toggle()
        await panel.settleAll()
        #expect(panel.stage == .result && !panel.isDone)
        #expect(panel.page?.dictation.problem?.fix == .tryAgain)
        await bed.llm.clean(with: .success([.writeDown("Buy milk")]))
        await bed.llm.reply(with: [.createTask(title: "Buy milk")])
        panel.tryAgain()
        await panel.settleAll()
        #expect(panel.page?.dictation.problem == nil)
        #expect(panel.page?.found.highlightedID != nil)
    }

    @Test func theNoteOpensInTheMainWindow() async throws {
        await dictate("Milk", finding: "Buy milk")
        var shown = 0
        panel.showMainWindow = { shown += 1 }
        let id = try #require(panel.page?.noteID)
        panel.openNote()
        #expect(panel.stage == nil && shown == 1)
        #expect(actions.navigator.takeShownNote() == id)
    }

    @Test func aHeldKeyMovesButAddsOnlyOnce() async throws {
        await dictate("Three things", finding: "One", "Two", "Three")
        let found = try #require(panel.page?.found)
        #expect(panel.press(.us(.downArrow), isRepeat: true))
        #expect(found.highlightedID == found.rows[1].id)
        #expect(panel.press(.us(.return), isRepeat: true))
        await panel.settleAll()
        #expect(try await bed.taskTitles().isEmpty)
    }

    @Test func otherKeysAreNotForThePanel() async {
        #expect(!panel.press(.us(.escape)))  // It is closed.
        await dictate("Milk", finding: "Buy milk")
        #expect(!panel.press(.us("x")))
        #expect(!panel.press(.us("q", [.command])))
        #expect(panel.stage == .result)
    }

    // MARK: What cannot be saved

    @Test func aTextThatCouldNotBeSavedIsKeptInQuickEntry() async throws {
        await speak(.hearing("Buy milk"))
        await bed.store.failNextApply(with: CommandError.storageFailed("The disk is full."))
        panel.toggle()
        await panel.settle()
        #expect(panel.stage == .failed)
        #expect(panel.problem?.hasPrefix("Not saved.") == true)
        #expect(store.load() == "Buy milk")
        actions.perform(.quickEntry)
        #expect(actions.quickEntry.text == "Buy milk")
    }
}
