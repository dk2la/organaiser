import Foundation
@testable import OrganaiserCore
import Testing

/// Captures from before a dictation was a Note: each has a Note now, with its id and its date.
struct CaptureNotesTests {
    static let day = Date(timeIntervalSince1970: 1_790_000_000)

    static func capture(
        _ transcript: String, status: CaptureStatus = .processed, proposals: [Proposal] = [], note: Note.ID? = nil
    ) -> Capture {
        Capture(
            id: UUID(), transcript: transcript, createdAt: day, status: status, proposals: proposals, noteID: note)
    }

    private func notes(_ commands: CommandLayer) async throws -> [Note] {
        try await commands.execute(ListNotes(), as: .user)
    }

    private func note(_ capture: Capture, in commands: CommandLayer) async throws -> Note {
        try await commands.execute(GetNote(note: capture.id), as: .user).note
    }

    // MARK: Making it

    @Test func aCaptureGetsANoteWithItsWordsItsDateAndItsId() async throws {
        let capture = Self.capture("Buy milk and call Anna")
        let store = InMemoryTrackerStore(records: [.capture(capture)])

        let made = try #require(try await notes(makeCommandLayer(store: store)).first)

        #expect(made.id == capture.id)
        #expect(made.title == "Buy milk and call Anna" && made.body.isEmpty)
        #expect(made.createdAt == Self.day && made.updatedAt == Self.day)
        #expect(made.projectID == nil && !made.isInTrash)
    }

    @Test func aLongTranscriptBeginsWithItsFirstClause() async throws {
        let capture = Self.capture("Ideas for the trip, we could rent a car in Tbilisi and drive to the mountains")
        let commands = makeCommandLayer(store: InMemoryTrackerStore(records: [.capture(capture)]))
        #expect(NoteText.text(of: try await note(capture, in: commands)) == """
            Ideas for the trip
            We could rent a car in Tbilisi and drive to the mountains
            """)
    }

    /// Nothing is written: the Captures stay as they are, and a Note is stored once somebody changes it.
    @Test func itSavesNothingAndLogsNothingHoweverOftenItRuns() async throws {
        let records = [Self.capture("Buy milk"), Self.capture("", status: .queued)].map { TrackerRecord.capture($0) }
        let store = InMemoryTrackerStore(records: records)
        let first = try await notes(makeCommandLayer(store: store))
        let commands = makeCommandLayer(store: store)
        #expect(try await notes(commands) == first)

        let updates = await commands.updates()
        await store.receiveRemote(records.map { .save($0) })
        for await _ in updates { break }

        #expect(first.count == 2)
        #expect(try await notes(commands) == first)
        #expect(try await commands.execute(ListActivityLog(), as: .user).isEmpty)
        let stored = try await store.load().filter { $0.status == nil }
        #expect(Set(stored) == Set(records))
    }

    @Test func aCaptureThatBelongsToANoteGetsNoOther() async throws {
        let garden = Note(id: UUID(), title: "Garden", body: "Seeds", createdAt: Self.day)
        let dictated = UUID()
        let commands = makeCommandLayer(store: InMemoryTrackerStore(records: [
            .note(garden), .capture(Self.capture("Garden\n\nSeeds", note: garden.id)),
            // Its Note was deleted for good.
            .capture(Capture(id: dictated, transcript: "Buy milk", createdAt: Self.day, noteID: dictated))
        ]))
        #expect(try await notes(commands) == [garden])
    }

    @Test(arguments: ["", " \n "])
    func aCaptureWithoutWordsGetsNone(_ transcript: String) async throws {
        let capture = Self.capture(transcript, status: .failed(reason: "Empty"))
        let commands = makeCommandLayer(store: InMemoryTrackerStore(records: [.capture(capture)]))
        #expect(try await notes(commands).isEmpty)
    }

    @Test func undecidedProposalsWithoutWordsHaveANoteToBeIn() async throws {
        let proposal = Proposal(id: UUID(), command: .createTask(CreateTask(title: "Buy milk")))
        let capture = Self.capture("", proposals: [proposal])
        let commands = makeCommandLayer(store: InMemoryTrackerStore(records: [.capture(capture)]))
        #expect(try await notes(commands).map(\.title) == ["Dictation"])
    }

    // MARK: Leaving alone what is there

    @Test func aNoteThatIsThereIsNotOverwritten() async throws {
        let capture = Self.capture("Buy milk")
        let own = Note(id: capture.id, title: "Shopping", body: "Milk, bread", createdAt: Self.day)
        let commands = makeCommandLayer(store: InMemoryTrackerStore(records: [.capture(capture), .note(own)]))
        #expect(try await notes(commands) == [own])
    }

    @Test func anEditStaysAndIsAnOrdinaryChange() async throws {
        let capture = Self.capture("Buy milk")
        let store = InMemoryTrackerStore(records: [.capture(capture)])
        let commands = makeCommandLayer(store: store)
        let made = try await note(capture, in: commands)
        _ = try await commands.execute(EditNote(note: capture.id, title: "Shopping", body: "Milk, bread"), as: .user)

        for commands in [commands, makeCommandLayer(store: store)] {
            let edited = try await note(capture, in: commands)
            #expect(edited.title == "Shopping" && edited.body == "Milk, bread")
            #expect(edited.createdAt == Self.day && edited.updatedAt > Self.day)
        }
        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        _ = try await commands.execute(UndoChange(entryID: entry.id), as: .user)
        for commands in [commands, makeCommandLayer(store: store)] {
            #expect(try await note(capture, in: commands) == made)
        }
    }

    @Test func aNoteInTrashStaysThere() async throws {
        let capture = Self.capture("Buy milk")
        let store = InMemoryTrackerStore(records: [.capture(capture)])
        let commands = makeCommandLayer(store: store)
        _ = try await commands.execute(DeleteNote(note: capture.id), as: .user)

        for commands in [commands, makeCommandLayer(store: store)] {
            #expect(try await notes(commands).isEmpty)
            #expect(try await commands.execute(ListTrash(), as: .user).map(\.title) == ["Buy milk"])
        }
        _ = try await commands.execute(RestoreFromTrash(item: capture.id), as: .user)
        #expect(try await notes(commands).map(\.title) == ["Buy milk"])
    }

    @Test func aNoteDeletedForGoodDoesNotComeBack() async throws {
        let capture = Self.capture("Buy milk")
        let store = InMemoryTrackerStore(records: [.capture(capture)])
        let commands = makeCommandLayer(store: store)
        _ = try await commands.execute(DeleteNote(note: capture.id), as: .user)
        _ = try await commands.execute(EmptyTrash(), as: .user)

        for commands in [commands, makeCommandLayer(store: store)] {
            #expect(try await notes(commands).isEmpty)
            let updates = await commands.updates()
            await store.receiveRemote([.save(.capture(capture))])
            for await _ in updates { break }
            #expect(try await notes(commands).isEmpty)
            #expect(try await commands.execute(ListTrash(), as: .user).isEmpty)
        }
        #expect(try await commands.execute(ListCaptures(), as: .user) == [capture])
    }

    /// Writing removes a Note without a text, without a stop in Trash.
    @Test func aNoteWhoseTextWasRemovedDoesNotComeBack() async throws {
        let capture = Self.capture("Buy milk")
        let store = InMemoryTrackerStore(records: [.capture(capture)])
        _ = try await makeCommandLayer(store: store).execute(
            WriteNote(note: capture.id, text: "", stretch: UUID()), as: .user)
        #expect(try await notes(makeCommandLayer(store: store)).isEmpty)
    }

    @Test func undoAndRedoOfDeletingForGoodCount() async throws {
        let capture = Self.capture("Buy milk")
        let store = InMemoryTrackerStore(records: [.capture(capture)])
        let commands = makeCommandLayer(store: store)
        _ = try await commands.execute(DeleteNote(note: capture.id), as: .user)
        _ = try await commands.execute(DeleteFromTrash(item: capture.id), as: .user)

        for isThere in [true, false, true] {
            let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
            _ = try await commands.execute(UndoChange(entryID: entry.id), as: .user)
            for commands in [commands, makeCommandLayer(store: store)] {
                #expect(try await commands.execute(ListTrash(), as: .user).count == (isThere ? 1 : 0))
                #expect(try await notes(commands).isEmpty)
            }
        }
    }

    /// An earlier version logged the Capture alone.
    @Test func theNoteGoesWithACaptureThatIsUndone() async throws {
        let capture = Self.capture("Buy milk")
        let entry = ActivityEntry(
            id: UUID(), time: Self.day, actor: .user, commandName: "capture_transcript", arguments: "{}",
            changes: [RecordChange(before: nil, after: .capture(capture))])
        let store = InMemoryTrackerStore(records: [.capture(capture), .activityEntry(entry)])
        let commands = makeCommandLayer(store: store)
        #expect(try await notes(commands).count == 1)

        _ = try await commands.execute(UndoChange(entryID: entry.id), as: .user)
        for commands in [commands, makeCommandLayer(store: store)] {
            #expect(try await notes(commands).isEmpty)
            #expect(try await commands.execute(ListCaptures(), as: .user).isEmpty)
        }
        let undo = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        _ = try await commands.execute(UndoChange(entryID: undo.id), as: .user)
        #expect(try await notes(commands).map(\.title) == ["Buy milk"])
    }

    // MARK: Audio that waits

    @Test func aCaptureWhoseAudioWaitsIsANoteThatSaysSo() async throws {
        let states: [CaptureStatus] = [.queued, .transcriptionFailed(reason: "Nothing was heard.")]
        let captures = states.map { Self.capture("", status: $0) }
        let commands = makeCommandLayer(store: InMemoryTrackerStore(records: captures.map { .capture($0) }))
        for capture in captures {
            let made = try await note(capture, in: commands)
            #expect(made.title == "Dictation")
            #expect(made.body == """
                The text of this dictation follows. Its audio is on the device it was recorded on.
                """)
        }
    }

    /// The device with the audio may still have an earlier version, which fills in the Capture alone.
    @Test func aNoteTheUserWroteInGetsTheWordsThatAnEarlierVersionKept() async throws {
        var capture = Self.capture("", status: .queued)
        let store = InMemoryTrackerStore(records: [.capture(capture)])
        let commands = makeCommandLayer(store: store)
        let waiting = NoteText.text(of: try await note(capture, in: commands))
        _ = try await commands.execute(
            WriteNote(note: capture.id, text: waiting + "\nAsk Anna", stretch: UUID()), as: .user)
        let stored = try await note(capture, in: commands)

        (capture.transcript, capture.status) = ("Buy milk", .processed)
        let updates = await commands.updates()
        await store.receiveRemote([.save(.capture(capture))])
        for await _ in updates { break }

        for commands in [commands, makeCommandLayer(store: store)] {
            let filled = try await note(capture, in: commands)
            #expect(NoteText.text(of: filled) == "Buy milk\nAsk Anna")
            #expect(filled.updatedAt == stored.updatedAt)
        }
        // Another device may have a newer version of it, so it is saved with the next change of the user.
        #expect(try await store.load().compactMap(\.note) == [stored])
        _ = try await commands.execute(EditNote(note: capture.id, body: "Ask Anna today"), as: .user)
        #expect(try await store.load().compactMap(\.note).map(NoteText.text) == ["Buy milk\nAsk Anna today"])
    }

    // MARK: Sync

    @Test func twoDevicesThatMigrateSeparatelyHaveTheSameNotes() async throws {
        let records = [
            Self.capture("Buy milk"), Self.capture("", status: .queued), Self.capture("")
        ].map { TrackerRecord.capture($0) }
        let mac = Device(records: records), iPhone = Device(records: records)
        #expect(try await notes(mac.commands).count == 2)
        #expect(try await notes(mac.commands) == (try await notes(iPhone.commands)))

        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }
        try await mac.waitForUpdate { await deliver(from: iPhone, to: mac) }

        #expect(try await notes(mac.commands).count == 2)
        #expect(try await notes(mac.commands) == (try await notes(iPhone.commands)))
    }

    @Test func aCaptureThatArrivesLateGetsItsNoteToo() async throws {
        let device = Device()
        #expect(try await notes(device.commands).isEmpty)
        try await device.waitForUpdate { await device.store.receiveRemote([.save(.capture(Self.capture("Late")))]) }
        #expect(try await notes(device.commands).map(\.title) == ["Late"])
    }

    @Test func whatOneDeviceChangedWinsOverTheNoteTheOtherMade() async throws {
        let edited = Self.capture("Buy milk"), trashed = Self.capture("Old"), deleted = Self.capture("Gone")
        let records = [edited, trashed, deleted].map { TrackerRecord.capture($0) }
        let mac = Device(records: records), iPhone = Device(records: records)
        #expect(try await notes(iPhone.commands).count == 3)
        _ = try await mac.commands.execute(EditNote(note: edited.id, title: "Shopping"), as: .user)
        _ = try await mac.commands.execute(DeleteNote(note: deleted.id), as: .user)
        _ = try await mac.commands.execute(DeleteFromTrash(item: deleted.id), as: .user)
        _ = try await mac.commands.execute(DeleteNote(note: trashed.id), as: .user)

        // iPhone opened before the Mac's changes came; a third device has them from the start.
        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }
        try await mac.waitForUpdate { await deliver(from: iPhone, to: mac) }
        let iPad = Device(records: await mac.store.recordsToUpload())

        for device in [mac, iPhone, iPad] {
            #expect(try await notes(device.commands).map(\.title) == ["Shopping"])
            #expect(try await device.commands.execute(ListTrash(), as: .user).map(\.title) == ["Old"])
        }
    }

    /// The deletion can arrive before the entry of the Activity log that tells about it.
    @Test func aNoteDeletedOnAnotherDeviceIsNotMadeAgainMeanwhile() async throws {
        let capture = Self.capture("Buy milk")
        let own = Note(id: capture.id, title: "Shopping", createdAt: Self.day)
        let device = Device(records: [.capture(capture), .note(own)])
        #expect(try await notes(device.commands) == [own])
        try await device.waitForUpdate {
            await device.store.receiveRemote([.delete(TrackerRecord.note(own).id)], isComplete: false)
        }
        #expect(try await notes(device.commands).isEmpty)
    }
}
