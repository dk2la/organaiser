import Foundation
@testable import OrganaiserCore
import Testing

/// What becomes of a Capture that names no Note, on the Notes screen: it is the dictation of the Note made of it.
@MainActor
struct CaptureInNoteTests {
    private static let words = "um buy milk and call Anna"
    private static let cleaned = LLMToolCall.call(
        "write_down", ["title": "Milk and Anna", "text": "Buy milk and call Anna."])
    private let bed = NotesTestbed()

    private var page: NotePageModel? { bed.notes.page }
    private var found: NoteFindingsModel? { page?.found }

    private func proposal(_ command: ProposedCommand, state: ProposalState = .pending) -> Proposal {
        Proposal(id: UUID(), command: command, state: state)
    }

    /// Brings in the Capture and opens its Note.
    @discardableResult
    private func open(
        _ transcript: String = words, status: CaptureStatus = .processed, proposals: [Proposal] = [],
        audio: Data? = nil
    ) async throws -> Capture {
        let capture = Capture(
            id: UUID(), transcript: transcript, createdAt: CaptureTestbed.now.addingTimeInterval(-86_400),
            status: status, proposals: proposals)
        if let audio { await bed.capture.audio.save(audio, for: capture.id) }
        try await bed.capture.receive([.save(.capture(capture))])
        await bed.refresh()
        bed.notes.open(capture.id)
        await bed.settle()
        return capture
    }

    // MARK: Proposals

    @Test func undecidedProposalsAreRowsUnderTheNoteAndDecidedOnesStayDecided() async throws {
        let task = try await bed.commands.execute(CreateTask(title: "Call Anna"), as: .user)
        var added = proposal(.createTask(CreateTask(title: "Call Anna")), state: .confirmed)
        added.createdItem = .task(id: task.id, key: task.key)
        let capture = try await open(proposals: [
            proposal(.createTask(CreateTask(title: "Buy milk"))), added,
            proposal(.createTask(CreateTask(title: "Um")), state: .discarded)
        ])

        #expect(found?.rows.map(\.title) == ["Buy milk", "Call Anna"])
        #expect(found?.rows.map(\.isAdded) == [false, true])
        #expect(page?.dictation.transcript == Self.words)
        #expect(page?.dictation.problem == nil && page?.dictation.isCleaning == false)

        await found?.addAll()
        await bed.settle()
        #expect(found?.rows.map(\.isAdded) == [true, true])
        #expect(try await bed.capture.taskTitles().sorted() == ["Buy milk", "Call Anna"])
        for reference in ["T-1", "T-2"] {
            #expect(try await bed.commands.execute(GetTask(task: reference), as: .user).note?.id == capture.id)
        }
        #expect(try await bed.commands.execute(ListCaptures(note: capture.id), as: .user).map(\.id) == [capture.id])
    }

    @Test func aTaskWhoseNoteIsInTrashShowsNone() async throws {
        let capture = try await open(proposals: [proposal(.createTask(CreateTask(title: "Buy milk")))])
        await found?.addAll()
        _ = try await bed.commands.execute(DeleteNote(note: capture.id), as: .user)
        #expect(try await bed.commands.execute(GetTask(task: "T-1"), as: .user).note == nil)
    }

    /// Captures could propose Notes and Projects too. A new search does not look for them.
    @Test func aProposedNoteOrProjectStaysAfterANewSearchAndCanBeOpened() async throws {
        await bed.capture.llm.reply(with: [.createTask(title: "Call Anna")])
        try await open(proposals: [
            proposal(.createTask(CreateTask(title: "Buy milk"))),
            proposal(.createNote(CreateNote(title: "Gift ideas"))),
            proposal(.createProject(CreateProject(name: "Garden", key: "GARDEN")))
        ])
        #expect(found?.rows.map(\.type) == [.task, .note, .project])
        await bed.press(.us(.return, [.command]))
        #expect(found?.rows.map(\.title) == ["Call Anna", "Gift ideas", "Garden"])

        await found?.addAll()
        await bed.settle()
        let rows = try #require(found?.rows)
        #expect(rows.map(\.isAdded) == [true, true, true])
        guard case .note(let note, _)? = rows[1].item, case .project(let project, _)? = rows[2].item else {
            Issue.record("Not added as a Note and a Project")
            return
        }
        await bed.screen.open(rows[1])
        #expect(bed.actions.navigator.path == [.note(note)])
        bed.actions.tracker.showsViewList = true  // Where the Tracker of the iPhone can have been left.
        await bed.screen.open(rows[2])
        #expect(bed.actions.navigator.selectedArea == .tracker)
        #expect(bed.actions.tracker.view == .project(project))
        #expect(!bed.actions.tracker.showsViewList)
    }

    /// A row has the types that are looked for, and the one it was proposed as.
    @Test func aProposedNoteOrProjectCanBecomeWhatIsLookedFor() async throws {
        try await open(proposals: [
            proposal(.createTask(CreateTask(title: "Buy milk"))),
            proposal(.createNote(CreateNote(title: "Gift ideas"))),
            proposal(.createProject(CreateProject(name: "Garden", key: "GARDEN")))
        ])
        let found = try #require(found)
        #expect(found.draftTypes.isEmpty)
        found.startEditing(found.rows[0].id)
        #expect(found.draftTypes == [.task, .event])
        found.changeDraft(to: .event)
        #expect(found.draftTypes == [.task, .event])
        found.startEditing(found.rows[1].id)
        #expect(found.draftTypes == [.task, .event, .note])
        found.changeDraft(to: .task)
        #expect(found.draftTypes == [.task, .event, .note])
        found.startEditing(found.rows[2].id)
        #expect(found.draftTypes == [.task, .event, .note, .project])
        // It has no Project key any more, so it cannot become a Project again.
        found.changeDraft(to: .note)
        #expect(found.draftTypes == [.task, .event, .note])
    }

    @Test func whatWasAddedIsNotProposedAgain() async throws {
        try await open(proposals: [proposal(.createTask(CreateTask(title: "Buy milk")))])
        await found?.addAll()
        await bed.press(.us(.return, [.command]))
        #expect(await bed.capture.llm.requests.last?.instructions.contains("Buy milk") == true)
    }

    // MARK: Audio that waits

    @Test func waitingAudioFillsInTheNoteWithTheCleanedText() async throws {
        let capture = try await open("", status: .queued, audio: Data(count: 6_400))
        #expect(bed.open == "Dictation")
        page?.type((page?.text ?? "") + "\nAnd bread")
        await page?.saveTexts()

        bed.capture.transcriber.use(.hearing(Self.words))
        await bed.capture.llm.clean(with: .success([Self.cleaned]))
        await bed.capture.llm.reply(with: [.createTask(title: "Buy milk")])
        #expect(await bed.capture.service.processQueue().map(\.id) == [capture.id])
        await bed.settle()

        #expect(page?.text == "Milk and Anna\nBuy milk and call Anna.\nAnd bread")
        #expect(page?.dictation.transcript == Self.words)
        #expect(found?.rows.map(\.title) == ["Buy milk"])
        #expect(await bed.capture.audio.audio(for: capture.id) == nil)
        #expect(try await bed.log().first == "retry_capture")
    }

    @Test func theAudioOfANoteInTrashStays() async throws {
        let audio = Data(count: 6_400)
        let capture = try await open("", status: .queued, audio: audio)
        _ = try await bed.commands.execute(DeleteNote(note: capture.id), as: .user)
        bed.capture.transcriber.use(.hearing(Self.words))

        #expect(await bed.capture.service.processQueue().isEmpty)
        #expect(await bed.capture.audio.audio(for: capture.id) == audio)
        #expect(try await bed.commands.execute(ListTrash(), as: .user).map(\.title) == ["Dictation"])
    }

    @Test func aFailedCaptureCanBeTriedAgainFromItsNote() async throws {
        try await open(status: .failed(reason: "OpenRouter is rate limiting requests. Try again in a moment."))
        #expect(page?.dictation.canCleanUp == true)
        await bed.capture.llm.clean(with: .success([Self.cleaned]))
        await bed.capture.llm.reply(with: [.createTask(title: "Buy milk")])
        bed.screen.finishDictation()
        await bed.settle()
        #expect(page?.text == "Milk and Anna\nBuy milk and call Anna.")
        #expect(found?.rows.map(\.title) == ["Buy milk"])
        #expect(page?.dictation.problem == nil)
    }

    /// An Agent can still work with a Capture whose Note the user deleted. The Note does not come back.
    @Test func anAgentCanRetryACaptureWithoutItsNote() async throws {
        let capture = try await open(status: .failed(reason: "No network"))
        _ = try await bed.commands.execute(DeleteNote(note: capture.id), as: .user)
        _ = try await bed.commands.execute(EmptyTrash(), as: .user)
        await bed.capture.llm.reply(with: [.createTask(title: "Buy milk")])

        let agent = Actor.agent(name: "Claude")
        let retried = try await bed.commands.execute(RetryCapture(capture: capture.id), as: agent)
        #expect(retried.status == .processed)
        let proposal = try #require(retried.proposals.first)
        _ = try await bed.commands.execute(ConfirmProposal(capture: capture.id, proposal: proposal.id), as: agent)
        #expect(try await bed.capture.taskTitles() == ["Buy milk"])
        #expect(await bed.capture.llm.cleaningRequests.isEmpty)
        #expect(try await bed.commands.execute(ListNotes(), as: .user).isEmpty)
    }

    // MARK: What an Agent captures

    @Test func aCaptureOfAnAgentHasItsNoteAtOnceAndBothAreOneChange() async throws {
        await bed.capture.llm.reply(with: [.createTask(title: "Buy milk")])
        let made = try await bed.commands.execute(
            CaptureTranscript(transcript: Self.words), as: .agent(name: "Claude"))
        #expect(made.noteID == nil)
        #expect(try await bed.commands.execute(ListCaptures(), as: .user) == [made])
        #expect(try await bed.commands.execute(GetNote(note: made.id), as: .user).note.title == Self.words)

        let entry = try #require(try await bed.commands.execute(ListActivityLog(), as: .user).first)
        #expect(entry.summary == "Created Note “\(Self.words)”")
        _ = try await bed.commands.execute(UndoChange(entryID: entry.id), as: .user)
        #expect(try await bed.commands.execute(ListNotes(), as: .user).isEmpty)
        #expect(try await bed.commands.execute(ListCaptures(), as: .user).isEmpty)
        #expect(try await bed.capture.restarted().commands.execute(ListNotes(), as: .user).isEmpty)
    }
}
