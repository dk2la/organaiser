import Foundation
import OrganaiserCore
import Testing

/// Two devices (say the Mac and the iPhone) syncing through the storage boundary.
/// The in-memory store stands in for the CloudKit adapter: `deliver(from:to:)` plays the
/// part of iCloud by handing one device's records to the other as remote changes.
struct SyncTests {
    @Test func aTaskCreatedOnOneDeviceAppearsOnTheOtherWithoutUserAction() async throws {
        let mac = Device()
        let iPhone = Device()
        _ = try await iPhone.board()  // The iPhone app is open and showing the board.

        _ = try await mac.commands.execute(CreateTask(title: "Buy milk"), as: .user)
        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }

        #expect(try await iPhone.taskTitles() == ["Buy milk"])
    }

    @Test func theOtherDevicesActivityLogEntriesArriveWithTheirActor() async throws {
        let mac = Device()
        let iPhone = Device()
        _ = try await iPhone.board()

        _ = try await mac.commands.execute(CreateTask(title: "Agent task"), as: .agent(name: "Claude"))
        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }

        let log = try await iPhone.commands.execute(ListActivityLog(), as: .user)
        #expect(log.map(\.commandName) == ["create_task"])
        #expect(log.map(\.actor) == [.agent(name: "Claude")])
    }

    @Test func aRecordDeletedOnTheOtherDeviceDisappears() async throws {
        let mac = Device()
        let iPhone = Device()
        let task = try await mac.commands.execute(CreateTask(title: "Gone soon"), as: .user)
        await deliver(from: mac, to: iPhone)
        #expect(try await iPhone.taskTitles() == ["Gone soon"])

        try await iPhone.waitForUpdate {
            await iPhone.store.receiveRemote([.delete(TrackerRecordID(kind: .task, name: task.id.uuidString))])
        }

        #expect(try await iPhone.taskTitles().isEmpty)
    }

    @Test func tasksCreatedOfflineOnBothDevicesAreAllKeptWithDistinctKeys() async throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let mac = Device(now: start)
        let iPhone = Device(now: start.addingTimeInterval(60))
        // Both devices are offline: each hands out T-1.
        _ = try await mac.commands.execute(CreateTask(title: "Written on the Mac"), as: .user)
        _ = try await iPhone.commands.execute(CreateTask(title: "Written on the iPhone"), as: .user)

        // The network returns and both devices exchange their changes.
        try await mac.waitForUpdate { await deliver(from: iPhone, to: mac) }
        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }

        for device in [mac, iPhone] {
            let tasks = try await device.board().groups.flatMap(\.tasks)
            #expect(tasks.map(\.title) == ["Written on the Mac", "Written on the iPhone"])
            // The earlier Task keeps its key; the later one is renumbered.
            #expect(tasks.map(\.key.description) == ["T-1", "T-2"])
            let next = try await device.commands.execute(CreateTask(title: "Next"), as: .user)
            #expect(next.key.description == "T-3")
        }
    }

    @Test func aRenumberedTaskKeyIsSavedSoItSyncsAndSurvivesARestart() async throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let mac = Device(now: start)
        let iPhone = Device(now: start.addingTimeInterval(60))
        _ = try await mac.commands.execute(CreateTask(title: "Written on the Mac"), as: .user)
        _ = try await iPhone.commands.execute(CreateTask(title: "Written on the iPhone"), as: .user)

        try await mac.waitForUpdate { await deliver(from: iPhone, to: mac) }

        let restarted = makeCommandLayer(store: mac.store)
        let tasks = try await restarted.execute(ListTasks(.board()), as: .user).groups.flatMap(\.tasks)
        #expect(tasks.map(\.key.description) == ["T-1", "T-2"])
    }

    @Test func aTaskKeyCounterNeverGoesDownWhenAnOlderCounterArrives() async throws {
        let mac = Device()
        let iPhone = Device()
        _ = try await mac.commands.execute(CreateTask(title: "One"), as: .user)
        await deliver(from: mac, to: iPhone)
        let olderCounter = try await mac.store.load().filter { $0.id.kind == .taskKeyCounter }
        _ = try await iPhone.commands.execute(CreateTask(title: "Two"), as: .user)
        _ = try await iPhone.commands.execute(CreateTask(title: "Three"), as: .user)

        // A stale copy of the counter (last number 1) arrives after the iPhone handed out T-3.
        try await iPhone.waitForUpdate { await iPhone.store.receiveRemote(olderCounter.map { .save($0) }) }

        let next = try await iPhone.commands.execute(CreateTask(title: "Four"), as: .user)
        #expect(next.key.description == "T-4")
    }

    @Test func duplicateTaskKeysThatSyncedWhileTheAppWasClosedAreRepairedOnLaunch() async throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let mac = Device(now: start)
        let iPhone = Device(now: start.addingTimeInterval(60))
        _ = try await iPhone.commands.execute(CreateTask(title: "Written on the iPhone"), as: .user)
        _ = try await mac.commands.execute(CreateTask(title: "Written on the Mac"), as: .user)
        let closedMac = InMemoryTrackerStore(records: try await mac.store.load())
        await closedMac.receiveRemote(try await iPhone.store.load().map { .save($0) })

        let launched = makeCommandLayer(store: closedMac)

        let tasks = try await launched.execute(ListTasks(.board()), as: .user).groups.flatMap(\.tasks)
        #expect(tasks.map(\.key.description) == ["T-1", "T-2"])
        #expect(try await launched.execute(CreateTask(title: "Next"), as: .user).key.description == "T-3")
    }

    @Test func whenSyncRemovesAllDataTheBoardStartsOverWithTheDefaultStatuses() async throws {
        // E.g. the user signed out of iCloud: the adapter removes the previous account's data.
        let iPhone = Device()
        _ = try await iPhone.commands.execute(CreateTask(title: "Old account"), as: .user)
        let everything = try await iPhone.store.load().map { TrackerChange.delete($0.id) }

        try await iPhone.waitForUpdate { await iPhone.store.receiveRemote(everything) }

        let board = try await iPhone.board()
        #expect(board.groups.map(\.name) == ["Backlog", "To Do", "In Progress", "Done", "Canceled"])
        #expect(board.groups.allSatisfy { $0.tasks.isEmpty })
        #expect(try await iPhone.commands.execute(CreateTask(title: "New"), as: .user).key.description == "T-1")
    }

    @Test func changesThatArriveBeforeTheAppFirstLoadsAreShown() async throws {
        let mac = Device()
        let iPhone = Device()
        _ = try await mac.commands.execute(CreateTask(title: "Early"), as: .user)

        await deliver(from: mac, to: iPhone)

        #expect(try await iPhone.taskTitles() == ["Early"])
    }
}

/// One device: its own store and command layer.
struct Device {
    let store: InMemoryTrackerStore
    let commands: CommandLayer

    init(records: [TrackerRecord] = [], now: Date = Date(timeIntervalSince1970: 1_800_000_000)) {
        store = InMemoryTrackerStore(records: records)
        commands = makeCommandLayer(store: store, now: now)
    }

    func board() async throws -> ViewResult {
        try await commands.execute(ListTasks(.board()), as: .user)
    }

    /// Titles of all Tasks on the board, oldest first.
    func taskTitles() async throws -> [String] {
        try await board().groups.flatMap(\.tasks).map(\.title)
    }

    /// Runs `action` and waits until the command layer reports a change of its data.
    func waitForUpdate(_ action: () async -> Void) async throws {
        let updates = await commands.updates()
        await action()
        var iterator = updates.makeAsyncIterator()
        _ = await iterator.next()
    }
}

/// Hands every record `source` may upload to `target` as changes fetched from iCloud.
func deliver(from source: Device, to target: Device) async {
    let records = await source.store.recordsToUpload()
    await target.store.receiveRemote(records.map { .save($0) })
}
