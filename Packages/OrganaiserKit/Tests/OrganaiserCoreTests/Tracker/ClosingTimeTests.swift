import Foundation
import OrganaiserCore
import Testing

/// A Task in an open category has no completion or cancellation time, and a closed one has the matching time, also
/// after an undo, after two devices changed the Task and its Status, and in data that was stored otherwise.
struct ClosingTimeTests {
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)
    private static let day: TimeInterval = 24 * 60 * 60

    private let clock = FixedWallClock(now: Self.start)
    private let store = InMemoryTrackerStore()
    private let commands: CommandLayer

    init() {
        commands = CommandLayer(store: store, clock: clock)
    }

    private func task(_ key: String, on commands: CommandLayer? = nil) async throws -> Task {
        try await (commands ?? self.commands).execute(GetTask(task: key), as: .user).task
    }

    @Test func undoingACategoryChangeReopensTheTasksThatMovedInSince() async throws {
        let review = try await commands.execute(CreateStatus(name: "Review", category: .started), as: .user)
        _ = try await commands.execute(CreateTask(title: "Ship"), as: .user)
        _ = try await commands.execute(SetStatusCategory(statusID: review.id, category: .completed), as: .user)
        let recategorized = try await commands.lastEntry()
        clock.advance(by: 60)
        _ = try await commands.execute(MoveTask(task: "T-1", statusID: review.id), as: .user)
        #expect(try await task("T-1").doneAt == Self.start + 60)

        clock.advance(by: 60)
        try await commands.execute(UndoChange(entryID: recategorized.id), as: .user)

        #expect(try await task("T-1").doneAt == nil)
        #expect(try await task("T-1", on: CommandLayer(store: store, clock: clock)).doneAt == nil)
        // Completed for real later, it is new in Done.
        clock.advance(by: 10 * Self.day)
        let done = try await commands.execute(MoveTask(task: "T-1", statusID: Status.done.id), as: .user)
        #expect(done.doneAt == clock.now)
    }

    @Test func undoingAnUndoneCategoryChangeClosesTheTasksThatMovedInSince() async throws {
        let review = try await commands.execute(CreateStatus(name: "Review", category: .completed), as: .user)
        _ = try await commands.execute(CreateStatus(name: "Shipped", category: .completed), as: .user)
        _ = try await commands.execute(CreateTask(title: "Ship"), as: .user)
        _ = try await commands.execute(SetStatusCategory(statusID: review.id, category: .started), as: .user)
        let recategorized = try await commands.lastEntry()
        _ = try await commands.execute(MoveTask(task: "T-1", statusID: review.id), as: .user)

        clock.advance(by: 120)
        try await commands.execute(UndoChange(entryID: recategorized.id), as: .user)

        #expect(try await task("T-1").doneAt == clock.now)
        // Undoing that restores what was.
        clock.advance(by: 60)
        try await commands.execute(UndoChange(entryID: try await commands.lastEntry().id), as: .user)
        #expect(try await task("T-1").doneAt == nil)
    }

    /// The Mac changes the category of Review while the iPhone, offline, moves a Task into it an hour later.
    @Test(arguments: [
        (StatusCategory.started, StatusCategory.completed), (.started, .canceled), (.completed, .started),
        (.completed, .canceled)
    ])
    func twoDevicesAgreeWhenOneChangesTheCategoryAndTheOtherMovesATaskIn(
        from old: StatusCategory, to new: StatusCategory
    ) async throws {
        let mac = Device(now: Self.start), iPhone = Device(now: Self.start + 3600)
        let review = try await mac.commands.execute(CreateStatus(name: "Review", category: old), as: .user)
        _ = try await mac.commands.execute(CreateStatus(name: "Other", category: old), as: .user)
        _ = try await mac.commands.execute(CreateTask(title: "Ship"), as: .user)
        await deliver(from: mac, to: iPhone)
        let synced = Set(try await mac.store.load())

        _ = try await mac.commands.execute(SetStatusCategory(statusID: review.id, category: new), as: .user)
        _ = try await iPhone.commands.execute(MoveTask(task: "T-1", statusID: review.id), as: .user)
        let ofMac = Set(try await mac.store.load()).subtracting(synced)
        let ofIPhone = Set(try await iPhone.store.load()).subtracting(synced)
        try await iPhone.waitForUpdate { await iPhone.store.receiveRemote(ofMac.map { .save($0) }) }
        // The Mac gets the Task before the Activity log entry that says when it was moved.
        let isLog = { (record: TrackerRecord) in record.id.kind == .activityEntry }
        try await mac.waitForUpdate {
            await mac.store.receiveRemote(ofIPhone.filter { !isLog($0) }.map { .save($0) }, isComplete: false)
        }
        try await mac.waitForUpdate { await mac.store.receiveRemote(ofIPhone.filter(isLog).map { .save($0) }) }

        let restarted = [mac, iPhone].map { makeCommandLayer(store: $0.store) }
        for commands in [mac.commands, iPhone.commands] + restarted {
            let task = try await task("T-1", on: commands)
            #expect(task.statusID == review.id)
            #expect(task.doneAt == (new == .completed ? Self.start + 3600 : nil))
            #expect(task.canceledAt == (new == .canceled ? Self.start + 3600 : nil))
        }
    }

    @Test func storedTasksWithTheWrongTimesAreReadRight() async throws {
        let open = Task(
            id: UUID(), key: TaskKey(prefix: "T", number: 1), title: "Open", statusID: Status.toDo.id,
            createdAt: Self.start, doneAt: Self.start)
        let closed = Task(
            id: UUID(), key: TaskKey(prefix: "T", number: 2), title: "Closed", statusID: Status.done.id,
            createdAt: Self.start)
        let store = InMemoryTrackerStore(records: Status.defaults.map { .status($0) } + [.task(open), .task(closed)])
        clock.advance(by: 30 * Self.day)

        let commands = CommandLayer(store: store, clock: clock)

        #expect(try await task("T-1", on: commands).doneAt == nil)
        #expect(try await task("T-2", on: commands).doneAt == Self.start)
        // It was closed long ago, so it is not in the way any more.
        let board = try await commands.execute(ListTasks(.board()), as: .user)
        #expect(board.groups.flatMap(\.tasks).map(\.title) == ["Open"])
        // Reading is not a change: a device that was offline must not overwrite newer ones.
        #expect(try await store.load().contains(.task(open)))
    }
}
