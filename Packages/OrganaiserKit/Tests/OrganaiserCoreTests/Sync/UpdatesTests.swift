import Foundation
@testable import OrganaiserCore
import Testing

/// Who hears of a change: screens that do not show what changed must not load again, all others must.
struct UpdatesTests {
    private let commands: CommandLayer
    private let store: InMemoryTrackerStore
    private let task = Task(
        id: UUID(), key: TaskKey(prefix: "T", number: 1), title: "Buy milk", statusID: Status.backlog.id,
        createdAt: Date(timeIntervalSince1970: 1_800_000_000))
    private let note = Note(id: UUID(), title: "Plan", createdAt: Date(timeIntervalSince1970: 1_800_000_000))

    init() async throws {
        store = InMemoryTrackerStore(
            records: Status.defaults.map(TrackerRecord.status) + [.task(task), .note(note)])
        commands = CommandLayer(store: store, clock: FixedWallClock(now: Date(timeIntervalSince1970: 1_800_000_000)))
        _ = try await commands.execute(ListProjects(), as: .user)
    }

    /// Whether someone who ignores these kinds hears of what `change` does.
    private func isHeard(
        ignoring ignored: Set<TrackerRecordID.Kind>, _ change: () async throws -> Void
    ) async rethrows -> Bool {
        let updates = await commands.updates(ignoring: ignored)
        try await change()
        await commands.endUpdates()
        for await _ in updates { return true }
        return false
    }

    private func write(as actor: Actor = .user) async throws {
        _ = try await commands.execute(
            WriteNote(note: note.id, text: "# Plan\n\(UUID())", stretch: UUID()), as: actor)
    }

    @Test func aNoteThatIsWrittenLeavesTheTasksAlone() async throws {
        #expect(try await !isHeard(ignoring: .besideTasks) { try await write() })
        #expect(try await isHeard(ignoring: .besideNotes) { try await write() })
        #expect(try await isHeard(ignoring: []) { try await write() })
    }

    @Test func aTaskThatMovesLeavesTheNotesAlone() async throws {
        let move = { _ = try await commands.execute(MoveTask(task: "T-1", category: .started), as: .user) }
        #expect(try await isHeard(ignoring: .besideTasks, move))
        let moveBack = { _ = try await commands.execute(MoveTask(task: "T-1", category: .backlog), as: .user) }
        #expect(try await !isHeard(ignoring: .besideNotes, moveBack))
    }

    /// What an Agent wrote makes its name one to choose from.
    @Test func whatAnAgentWritesIsHeardWhereAgentsAreListed() async throws {
        #expect(try await isHeard(ignoring: .besideTasks) { try await write(as: .agent(name: "Claude")) })
    }

    /// When a Task was changed last follows from the Activity log, whose entries can arrive on their own.
    @Test func anEntryFromAnotherDeviceIsHeardByWhatItIsAbout() async throws {
        var renamed = task
        renamed.title = "Buy oat milk"
        let aboutTask = OldTrackerData.entry(
            "edit_task", [RecordChange(before: .task(task), after: .task(renamed))])
        let aboutNote = OldTrackerData.entry("write_note", [RecordChange(before: nil, after: .note(note))])

        for (entry, isHeard) in [(aboutTask, true), (aboutNote, false)] {
            #expect(await self.isHeard(ignoring: .besideTasks) {
                await commands.receiveRemote(RemoteChanges([.save(.activityEntry(entry))], isComplete: true))
            } == isHeard)
        }
        #expect(await isHeard(ignoring: .besideTasks) {
            let removed = TrackerRecord.activityEntry(aboutTask).id
            await commands.receiveRemote(RemoteChanges([.delete(removed)], isComplete: true))
        })
    }

    /// Only then may the end of a sprint be recorded.
    @Test func everyoneHearsOfTheEndOfAFetch() async throws {
        var edited = note
        edited.body = "More"
        #expect(await !isHeard(ignoring: .besideTasks) {
            await commands.receiveRemote(RemoteChanges([.save(.note(edited))], isComplete: false))
        })
        #expect(await isHeard(ignoring: .besideTasks) {
            await commands.receiveRemote(RemoteChanges([], isComplete: true))
        })
    }
}

private extension CommandLayer {
    /// Ends every stream, which still gives what is in it.
    func endUpdates() {
        for subscriber in updateSubscribers.values { subscriber.stream.finish() }
    }
}
