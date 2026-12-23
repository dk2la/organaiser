import Foundation
import OrganaiserCore
import Testing

/// The default Statuses a new device adds by itself are provisional: the ones in iCloud win.
struct StatusSyncTests {
    @Test func aNewDeviceTakesOverTheStatusesInICloudInsteadOfResettingThem() async throws {
        let mac = try await deviceWithChangedStatuses()
        let iPhone = Device()
        _ = try await iPhone.board()  // Opened before the first sync: it shows the default Statuses.

        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }
        await deliver(from: iPhone, to: mac)

        for device in [mac, iPhone] {
            #expect(try await device.statusNames() == ["Backlog", "In Progress", "Next", "Review", "Shipped"])
        }
        let restarted = makeCommandLayer(store: iPhone.store)
        let statuses = try await restarted.execute(ListStatuses(), as: .user)
        #expect(statuses.map(\.name) == ["Backlog", "In Progress", "Next", "Review", "Shipped"])
    }

    @Test func aNewDeviceUploadsNoDefaultStatusesBeforeItFetchedEverything() async throws {
        let iPhone = Device()
        _ = try await iPhone.commands.execute(CreateTask(title: "Offline"), as: .user)

        #expect(await iPhone.store.recordsToUpload().filter { $0.id.kind == .status }.isEmpty)
    }

    @Test func theFirstDeviceKeepsAndUploadsTheDefaultStatuses() async throws {
        let mac = Device()
        _ = try await mac.board()

        await mac.store.receiveRemote([])  // The first complete fetch: iCloud is empty.

        #expect(try await mac.statusNames() == ["Backlog", "To Do", "In Progress", "On Hold", "Done"])
        #expect(await mac.store.recordsToUpload().filter { $0.id.kind == .status }.count == 5)
    }

    @Test func aStatusAddedOnTheFirstDeviceBeforeItsFirstSyncDoesNotCostItTheDefaults() async throws {
        let mac = Device()
        _ = try await mac.commands.execute(CreateStatus(name: "Review"), as: .user)

        await mac.store.receiveRemote([])

        #expect(try await mac.statusNames() == ["Backlog", "To Do", "In Progress", "On Hold", "Review", "Done"])
    }

    @Test func changesToTheDefaultsOfANewDeviceLoseToTheStatusesInICloud() async throws {
        let mac = try await deviceWithChangedStatuses()
        let iPhone = Device()
        let toDo = try await iPhone.status(named: "To Do")
        _ = try await iPhone.commands.execute(RenameStatus(statusID: toDo.id, name: "Soon"), as: .user)
        // Adding a Status renumbers Done, which must not make the default Done win.
        _ = try await iPhone.commands.execute(CreateStatus(name: "Waiting"), as: .user)

        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }

        #expect(try await iPhone.statusNames() == ["Backlog", "In Progress", "Next", "Review", "Waiting", "Shipped"])
    }

    @Test func aTaskInADefaultStatusThatICloudDoesNotHaveMovesToBacklog() async throws {
        let mac = try await deviceWithChangedStatuses()
        let iPhone = Device()
        let onHold = try await iPhone.status(named: "On Hold")
        _ = try await iPhone.commands.execute(CreateTask(title: "Paused", statusID: onHold.id), as: .user)

        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }
        try await mac.waitForUpdate { await deliver(from: iPhone, to: mac) }

        for device in [mac, iPhone] {
            #expect(try await device.taskTitles(in: "Backlog") == ["Paused"])
        }
        let restarted = makeCommandLayer(store: iPhone.store)
        let board = try await restarted.execute(ListBoard(), as: .user)
        #expect(board.columns[0].tasks.map(\.title) == ["Paused"])
    }

    @Test func aTaskWhoseStatusTheOtherDeviceDeletedMovesToBacklog() async throws {
        let mac = try await deviceWithChangedStatuses()
        let iPhone = Device()
        await deliver(from: mac, to: iPhone)
        let review = try await iPhone.status(named: "Review")
        // Offline: the Mac deletes the Status while the iPhone creates a Task in it.
        _ = try await mac.commands.execute(DeleteStatus(statusID: review.id), as: .user)
        _ = try await iPhone.commands.execute(CreateTask(title: "Check it", statusID: review.id), as: .user)

        try await iPhone.waitForUpdate {
            await iPhone.store.receiveRemote([.delete(TrackerRecordID(kind: .status, name: review.id.uuidString))])
        }

        #expect(try await iPhone.taskTitles(in: "Backlog") == ["Check it"])
    }

    @Test func aTaskThatArrivesBeforeItsStatusKeepsIt() async throws {
        let mac = try await deviceWithChangedStatuses()
        let review = try await mac.status(named: "Review")
        _ = try await mac.commands.execute(CreateTask(title: "Check it", statusID: review.id), as: .user)
        let iPhone = Device()
        _ = try await iPhone.board()
        let records = await mac.store.recordsToUpload()

        // iCloud hands out one fetch in several batches, in any order.
        try await iPhone.waitForUpdate {
            await iPhone.store.receiveRemote(
                records.filter { $0.id.kind != .status }.map { .save($0) }, isComplete: false)
        }
        _ = try await iPhone.board()
        try await iPhone.waitForUpdate {
            await iPhone.store.receiveRemote(records.filter { $0.id.kind == .status }.map { .save($0) })
        }

        #expect(try await iPhone.taskTitles(in: "Review") == ["Check it"])
    }

    @Test func onlyDefaultStatusesAreDroppedWhenICloudDoesNotHaveThem() async throws {
        let mac = Device()
        let review = Status(id: UUID(), name: "Review", position: 2)
        try await mac.store.apply((Status.defaults + [review]).map { .saveProvisional(.status($0)) })
        _ = try await mac.board()
        let iCloud = Status.defaults.filter { $0.name != "To Do" }

        try await mac.waitForUpdate { await mac.store.receiveRemote(iCloud.map { .save(.status($0)) }) }

        #expect(Set(try await mac.statusNames()) == ["Backlog", "Review", "In Progress", "On Hold", "Done"])
        #expect(await mac.store.recordsToUpload().contains(.status(review)))
    }

    @Test func aBoardNeverLosesBacklogAndDone() async throws {
        let iPhone = Device()
        _ = try await iPhone.board()
        let review = Status(id: UUID(), name: "Review", position: 1)

        try await iPhone.waitForUpdate { await iPhone.store.receiveRemote([.save(.status(review))]) }

        #expect(try await iPhone.statusNames() == ["Backlog", "Review", "Done"])
    }

    @Test func statusesThatArriveWhileANewDeviceSavesItsDefaultsReplaceThem() async throws {
        let mac = try await deviceWithChangedStatuses()
        let records = await mac.store.recordsToUpload()
        let store = SyncingDuringFirstSaveStore(arriving: records)

        let clock = FixedWallClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let commands = CommandLayer(store: store, clock: clock)
        let statuses = try await commands.execute(ListStatuses(), as: .user)

        #expect(statuses.map(\.name) == ["Backlog", "In Progress", "Next", "Review", "Shipped"])
    }

    /// A device in use whose owner renamed To Do and Done, moved In Progress first, added Review and deleted On Hold.
    private func deviceWithChangedStatuses() async throws -> Device {
        let device = Device()
        _ = try await device.board()
        await device.store.receiveRemote([])
        let commands = device.commands
        func id(_ name: String) async throws -> Status.ID { try await device.status(named: name).id }
        _ = try await commands.execute(MoveStatus(statusID: id("In Progress"), position: 1), as: .user)
        _ = try await commands.execute(RenameStatus(statusID: id("To Do"), name: "Next"), as: .user)
        _ = try await commands.execute(RenameStatus(statusID: id("Done"), name: "Shipped"), as: .user)
        _ = try await commands.execute(DeleteStatus(statusID: id("On Hold")), as: .user)
        _ = try await commands.execute(CreateStatus(name: "Review"), as: .user)
        return device
    }
}

private extension Device {
    func statusNames() async throws -> [String] {
        try await commands.execute(ListStatuses(), as: .user).map(\.name)
    }

    func status(named name: String) async throws -> Status {
        try #require(try await commands.execute(ListStatuses(), as: .user).first { $0.name == name })
    }

    func taskTitles(in status: String) async throws -> [String] {
        try await board().columns.filter { $0.status.name == status }.flatMap(\.tasks).map(\.title)
    }
}

/// A store whose iCloud data arrives in the middle of the first save, as on a new device with a fast connection.
private actor SyncingDuringFirstSaveStore: TrackerStore {
    private let store = InMemoryTrackerStore()
    private var arriving: [TrackerRecord]?

    init(arriving: [TrackerRecord]) {
        self.arriving = arriving
    }

    func load() async throws -> [TrackerRecord] { try await store.load() }

    func apply(_ changes: [TrackerChange]) async throws {
        try await store.apply(changes)
        guard let records = arriving else { return }
        arriving = nil
        await store.receiveRemote(records.map { .save($0) })
        // The command layer hears about it before the save returns.
        try await _Concurrency.Task.sleep(for: .milliseconds(50))
    }

    func remoteChanges() async -> AsyncStream<RemoteChanges> { await store.remoteChanges() }
}
