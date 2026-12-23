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
            #expect(try await device.statusNames() == ["Backlog", "Next", "In Review", "Shipped", "Canceled"])
        }
        let restarted = makeCommandLayer(store: iPhone.store)
        let statuses = try await restarted.execute(ListStatuses(), as: .user)
        #expect(statuses.map(\.name) == ["Backlog", "Next", "In Review", "Shipped", "Canceled"])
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

        #expect(try await mac.statusNames() == ["Backlog", "To Do", "In Progress", "Done", "Canceled"])
        #expect(await mac.store.recordsToUpload().filter { $0.id.kind == .status }.count == 5)
    }

    @Test func aStatusAddedOnTheFirstDeviceBeforeItsFirstSyncDoesNotCostItTheDefaults() async throws {
        let mac = Device()
        _ = try await mac.commands.execute(CreateStatus(name: "Review", category: .started), as: .user)

        await mac.store.receiveRemote([])

        #expect(try await mac.statusNames() == ["Backlog", "To Do", "In Progress", "Review", "Done", "Canceled"])
    }

    @Test func changesToTheDefaultsOfANewDeviceLoseToTheStatusesInICloud() async throws {
        let mac = try await deviceWithChangedStatuses()
        let iPhone = Device()
        let toDo = try await iPhone.status(named: "To Do")
        _ = try await iPhone.commands.execute(RenameStatus(statusID: toDo.id, name: "Soon"), as: .user)
        _ = try await iPhone.commands.execute(CreateStatus(name: "Waiting", category: .started), as: .user)

        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }

        #expect(try await iPhone.statusNames() == ["Backlog", "Next", "In Review", "Waiting", "Shipped", "Canceled"])
    }

    @Test func aDefaultStatusThatICloudDoesNotHaveStaysWhileATaskIsInIt() async throws {
        let mac = try await deviceWithChangedStatuses()
        let iPhone = Device()
        let inProgress = try await iPhone.status(named: "In Progress")
        _ = try await iPhone.commands.execute(CreateTask(title: "Paused", statusID: inProgress.id), as: .user)

        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }
        try await mac.waitForUpdate { await deliver(from: iPhone, to: mac) }

        let names: Set = ["Backlog", "Next", "In Progress", "In Review", "Shipped", "Canceled"]
        for device in [mac, iPhone] {
            #expect(try await device.taskTitles(in: "In Progress") == ["Paused"])
            #expect(Set(try await device.statusNames()) == names)
        }
        let restarted = makeCommandLayer(store: iPhone.store)
        #expect(try await restarted.statusName(of: "T-1") == "In Progress")
    }

    @Test func aTaskWhoseStatusTheOtherDeviceDeletedMovesToBacklog() async throws {
        let mac = try await deviceWithChangedStatuses()
        let iPhone = Device()
        await deliver(from: mac, to: iPhone)
        let review = try await iPhone.status(named: "In Review")
        // Offline: the Mac deletes the Status while the iPhone creates a Task in it.
        _ = try await mac.commands.execute(CreateStatus(name: "Doing", category: .started), as: .user)
        _ = try await mac.commands.execute(DeleteStatus(statusID: review.id), as: .user)
        _ = try await iPhone.commands.execute(CreateTask(title: "Check it", statusID: review.id), as: .user)

        try await iPhone.waitForUpdate {
            await iPhone.store.receiveRemote([.delete(TrackerRecordID(kind: .status, name: review.id.uuidString))])
        }

        #expect(try await iPhone.taskTitles(in: "Backlog") == ["Check it"])
    }

    @Test func aDeletionUndoneOnTwoDevicesGivesTheStatusTheSameFreeName() async throws {
        let mac = try await deviceWithChangedStatuses()
        let review = try await mac.status(named: "In Review")
        _ = try await mac.commands.execute(CreateTask(title: "Check it", statusID: review.id), as: .user)
        _ = try await mac.commands.execute(CreateStatus(name: "Doing", category: .started), as: .user)
        _ = try await mac.commands.execute(DeleteStatus(statusID: review.id), as: .user)
        let deletion = try #require(try await mac.commands.execute(ListActivityLog(), as: .user).first)
        _ = try await mac.commands.execute(CreateStatus(name: "in review", category: .unstarted), as: .user)
        let iPhone = Device()
        await deliver(from: mac, to: iPhone)

        // Both offline.
        for device in [mac, iPhone] {
            _ = try await device.commands.execute(UndoChange(entryID: deletion.id), as: .user)
        }
        let undone = try await mac.commands.execute(ListStatuses(), as: .user)
        #expect(try await iPhone.commands.execute(ListStatuses(), as: .user) == undone)
        await deliver(from: mac, to: iPhone)
        await deliver(from: iPhone, to: mac)

        for device in [mac, iPhone] {
            let restarted = makeCommandLayer(store: device.store)
            #expect(try await restarted.execute(ListStatuses(), as: .user) == undone)
            #expect(try await device.status(named: "In Review 2").id == review.id)
            #expect(try await device.taskTitles(in: "In Review 2") == ["Check it"])
        }
    }

    @Test func aTaskThatArrivesBeforeItsStatusKeepsIt() async throws {
        let mac = try await deviceWithChangedStatuses()
        let review = try await mac.status(named: "In Review")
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

        #expect(try await iPhone.taskTitles(in: "In Review") == ["Check it"])
    }

    @Test func onlyDefaultStatusesAreDroppedWhenICloudReplacedThem() async throws {
        let mac = Device()
        let review = Status(id: UUID(), name: "Review", position: 5, category: .started)
        try await mac.store.apply((Status.defaults + [review]).map { .saveProvisional(.status($0)) })
        _ = try await mac.board()
        let next = Status(id: UUID(), name: "Next", position: 1, category: .unstarted)
        let iCloud = Status.defaults.filter { $0 != .toDo } + [next]

        try await mac.waitForUpdate { await mac.store.receiveRemote(iCloud.map { .save(.status($0)) }) }

        #expect(try await mac.statusNames() == ["Backlog", "Next", "In Progress", "Review", "Done", "Canceled"])
        #expect(await mac.store.recordsToUpload().contains(.status(review)))
    }

    @Test func aBoardNeverLosesACategory() async throws {
        let iPhone = Device()
        _ = try await iPhone.board()
        let review = Status(id: UUID(), name: "Review", position: 1, category: .started)

        try await iPhone.waitForUpdate { await iPhone.store.receiveRemote([.save(.status(review))]) }

        #expect(try await iPhone.statusNames() == ["Backlog", "To Do", "Review", "Done", "Canceled"])
    }

    @Test func statusesThatArriveWhileANewDeviceSavesItsDefaultsReplaceThem() async throws {
        let mac = try await deviceWithChangedStatuses()
        let records = await mac.store.recordsToUpload()
        let store = SyncingDuringFirstSaveStore(arriving: records)

        let clock = FixedWallClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let commands = CommandLayer(store: store, clock: clock)
        let statuses = try await commands.execute(ListStatuses(), as: .user)

        #expect(statuses.map(\.name) == ["Backlog", "Next", "In Review", "Shipped", "Canceled"])
    }

    @Test func aClosedTaskWhoseStatusTheOtherDeviceDeletedStaysClosed() async throws {
        let iPhone = Device()
        let commands = iPhone.commands
        let released = try await commands.execute(CreateStatus(name: "Released", category: .completed), as: .user)
        let dropped = try await commands.execute(CreateStatus(name: "Dropped", category: .canceled), as: .user)
        _ = try await commands.execute(CreateTask(title: "Ship", statusID: released.id), as: .user)
        _ = try await commands.execute(CreateTask(title: "Idea", statusID: dropped.id), as: .user)

        try await iPhone.waitForUpdate {
            await iPhone.store.receiveRemote([released, dropped].map {
                .delete(TrackerRecordID(kind: .status, name: $0.id.uuidString))
            })
        }

        #expect(try await iPhone.taskTitles(in: "Done") == ["Ship"])
        #expect(try await iPhone.taskTitles(in: "Canceled") == ["Idea"])
    }

    /// A device in use whose owner renamed To Do and Done, and replaced In Progress with In Review.
    private func deviceWithChangedStatuses() async throws -> Device {
        let device = Device()
        _ = try await device.board()
        await device.store.receiveRemote([])
        let commands = device.commands
        func id(_ name: String) async throws -> Status.ID { try await device.status(named: name).id }
        _ = try await commands.execute(RenameStatus(statusID: id("To Do"), name: "Next"), as: .user)
        _ = try await commands.execute(RenameStatus(statusID: id("Done"), name: "Shipped"), as: .user)
        _ = try await commands.execute(CreateStatus(name: "In Review", category: .started), as: .user)
        _ = try await commands.execute(DeleteStatus(statusID: id("In Progress")), as: .user)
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
        try await board().groups.filter { $0.name == status }.flatMap(\.tasks).map(\.title)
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
