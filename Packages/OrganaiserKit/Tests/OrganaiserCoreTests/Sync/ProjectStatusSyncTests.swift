import Foundation
import OrganaiserCore
import Testing

/// Two devices, the shared set of Statuses of earlier versions, and the sets of Projects made from it.
struct ProjectStatusSyncTests {
    private static let onHold = OldTrackerData.id(4)
    private static let review = 77
    private let org = OldTrackerData.project("Organaiser", "ORG")

    /// iCloud as an earlier version left it: renamed and own Statuses, and a Project with a Task in each.
    private let oldRecords: [TrackerRecord]

    init() throws {
        let statuses = [
            OldTrackerData.backlog, OldTrackerData.status(2, "Next", position: 1), OldTrackerData.inProgress,
            OldTrackerData.onHold, OldTrackerData.status(Self.review, "Review", position: 4), OldTrackerData.done
        ]
        let tasks = [
            OldTrackerData.task(1, "Soon", in: 2, project: org), OldTrackerData.task(2, "Paused", in: 4, project: org),
            OldTrackerData.task(3, "Checked", in: Self.review, project: org), OldTrackerData.task(1, "Loose", in: 4)
        ]
        oldRecords = try OldTrackerData.records(statuses) + [.project(org)] + tasks.map { .task($0) }
    }

    private static let migrated = ["Next": ["Soon"], "On Hold": ["Paused"], "Review": ["Checked"]]
    private static let migratedNames =
        ["Backlog", "Next", "In Progress", "On Hold", "Review", "Done", "Canceled"]

    /// What a batch of a fetch can hold, and every order the batches can come in.
    private enum Batch: CaseIterable {
        case sharedStatuses, projectStatuses, projects, tasks, rest

        func contains(_ record: TrackerRecord) -> Bool {
            switch record {
            case .status(let status): self == (status.projectID == nil ? .sharedStatuses : .projectStatuses)
            case .project: self == .projects
            case .task: self == .tasks
            default: self == .rest
            }
        }

        static let orders: [[Batch]] = orders(of: allCases)

        private static func orders(of batches: [Batch]) -> [[Batch]] {
            guard batches.count > 1 else { return [batches] }
            return batches.flatMap { first in orders(of: batches.filter { $0 != first }).map { [first] + $0 } }
        }
    }

    /// Hands over `records` in several batches of one fetch while the device is in use; the last is complete.
    private func fetch(_ records: [TrackerRecord], in order: [Batch], on device: Device) async throws {
        let batches = order.map { batch in records.filter(batch.contains) }.filter { !$0.isEmpty }
        for (index, batch) in batches.enumerated() {
            try await device.waitForUpdate {
                await device.store.receiveRemote(
                    batch.map { .save($0) }, isComplete: index == batches.count - 1)
            }
            _ = try await device.board()
        }
    }

    /// The Statuses the device saved after the first complete fetch wait for another one.
    private func finishSyncing(_ device: Device) async {
        await device.store.receiveRemote([])
    }

    private func expectSame(_ devices: [Device], sourceLocation: SourceLocation = #_sourceLocation) async throws {
        let first = try #require(devices.first).commands
        for device in devices {
            for commands in [device.commands, makeCommandLayer(store: device.store)] {
                #expect(try await commands.statuses("ORG") == (try await first.statuses("ORG")),
                        sourceLocation: sourceLocation)
                #expect(try await commands.statuses() == (try await first.statuses()), sourceLocation: sourceLocation)
                #expect(try await commands.board("ORG") == (try await first.board("ORG")),
                        sourceLocation: sourceLocation)
            }
        }
    }

    // MARK: Migrating

    @Test func twoDevicesThatMigrateSeparatelyEndUpTheSame() async throws {
        let mac = Device(records: oldRecords), iPhone = Device(records: oldRecords)
        #expect(try await mac.commands.board("ORG") == Self.migrated)
        try await expectSame([mac, iPhone])
        for device in [mac, iPhone] {
            try await device.waitForUpdate { await device.store.receiveRemote(oldRecords.map { .save($0) }) }
            await finishSyncing(device)
        }

        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }
        try await mac.waitForUpdate { await deliver(from: iPhone, to: mac) }

        #expect(try await mac.commands.statusNames("ORG") == Self.migratedNames)
        #expect(try await mac.commands.board("ORG") == Self.migrated)
        try await expectSame([mac, iPhone])
        #expect(Set(await mac.store.recordsToUpload()) == Set(await iPhone.store.recordsToUpload()))
    }

    /// On a new device the shared set starts as the default Statuses, until the real one arrives.
    @Test(arguments: Batch.orders.filter { $0.last == .rest && $0[3] == .projectStatuses })
    private func oldDataThatArrivesInAnyOrderIsMigratedCompletely(order: [Batch]) async throws {
        let iPhone = Device()
        _ = try await iPhone.board()

        try await fetch(oldRecords, in: order, on: iPhone)
        await finishSyncing(iPhone)

        #expect(try await iPhone.commands.statusNames("ORG") == Self.migratedNames)
        #expect(try await iPhone.commands.board("ORG") == Self.migrated)
        #expect(try await iPhone.commands.statusName(of: "T-1") == "On Hold")
        try await expectSame([iPhone])
        let copies = await iPhone.store.recordsToUpload().filter { $0.projectOfStatus == org.id }
        #expect(copies.count == Self.migratedNames.count)
    }

    /// A Mac that migrated, changed the set of the Project and moved a Task; `iPhone` is new or has the old data.
    @Test(arguments: Batch.orders, [false, true])
    private func theChangedSetOfAProjectWinsInWhateverOrderItArrives(
        order: [Batch], iPhoneHasOldData: Bool
    ) async throws {
        let mac = try await changedMac()
        let iPhone = Device(records: iPhoneHasOldData ? oldRecords : [])
        _ = try await iPhone.board()

        try await fetch(await mac.store.recordsToUpload(), in: order, on: iPhone)
        await finishSyncing(iPhone)
        _ = try await iPhone.board()

        #expect(try await iPhone.commands.statusNames("ORG")
            == ["Backlog", "Soon", "In Progress", "Review", "Testing", "Done", "Canceled"])
        // The Task from On Hold moved with the deletion of its Status.
        #expect(try await iPhone.commands.board("ORG")
            == ["Soon": ["Soon"], "In Progress": ["Paused"], "Testing": ["Checked"]])
        try await expectSame([mac, iPhone])
        let known = Set(await mac.store.recordsToUpload().map(\.id))
        #expect(await iPhone.store.recordsToUpload().allSatisfy { known.contains($0.id) })
    }

    /// After the migration ORG has no On Hold, To Do is called Soon and there is a Status Testing.
    private func changedMac() async throws -> Device {
        let mac = Device(records: oldRecords)
        let commands = mac.commands
        _ = try await mac.board()
        try await mac.waitForUpdate { await mac.store.receiveRemote(oldRecords.map { .save($0) }) }
        try await commands.execute(
            DeleteStatus(statusID: try await commands.status("On Hold", in: "ORG").id), as: .user)
        _ = try await commands.execute(
            RenameStatus(statusID: try await commands.status("Next", in: "ORG").id, name: "Soon"), as: .user)
        let testing = try await commands.execute(
            CreateStatus(name: "Testing", category: .started, projectKey: "ORG"), as: .user)
        _ = try await commands.execute(MoveTask(task: "ORG-3", statusID: testing.id), as: .user)
        await finishSyncing(mac)
        return mac
    }

    @Test func migratingChangesNoTaskSoItCannotOverwriteNewerChanges() async throws {
        let iPhone = Device(records: oldRecords)
        _ = try await iPhone.board()
        try await iPhone.waitForUpdate { await iPhone.store.receiveRemote([]) }
        await finishSyncing(iPhone)

        let tasks = Set(oldRecords.filter { $0.id.kind == .task })

        #expect(Set(await iPhone.store.recordsToUpload()).isSuperset(of: tasks))
    }

    // MARK: Devices that did not migrate

    @Test func aStatusAnEarlierVersionAddedAfterTheMigrationIsKeptForItsTask() async throws {
        let mac = try await changedMac()
        let waiting = try OldTrackerData.records([OldTrackerData.status(88, "Waiting", position: 6)])
        let task = OldTrackerData.task(9, "From the old app", in: 88, project: org)

        // The Task comes first, its Status in a later fetch.
        try await mac.waitForUpdate { await mac.store.receiveRemote([.save(.task(task))], isComplete: false) }
        try await mac.waitForUpdate { await mac.store.receiveRemote(waiting.map { .save($0) }) }
        await finishSyncing(mac)

        for commands in [mac.commands, makeCommandLayer(store: mac.store)] {
            #expect(try await commands.statusName(of: "ORG-9") == "Waiting")
            #expect(try await commands.status("Waiting", in: "ORG").category == .started)
        }
        #expect(await mac.store.recordsToUpload().contains { $0.projectOfStatus == org.id && $0.name == "Waiting" })
    }

    @Test func aTaskFromAnEarlierVersionDoesNotBringBackAStatusDeletedFromItsProject() async throws {
        let mac = try await changedMac()
        let task = OldTrackerData.task(9, "From the old app", in: 4, project: org)

        try await mac.waitForUpdate { await mac.store.receiveRemote([.save(.task(task))]) }

        for commands in [mac.commands, makeCommandLayer(store: mac.store)] {
            #expect(try await commands.statusName(of: "ORG-9") == "In Progress")
            #expect(!(try await commands.statusNames("ORG")).contains("On Hold"))
        }
    }

    @Test func aProjectThatArrivesAfterASharedStatusWasDeletedStillGetsItForItsTasks() async throws {
        let shared = oldRecords.filter { $0.id.kind == .status }
        let mac = Device(records: shared)
        await mac.store.receiveRemote(shared.map { .save($0) })
        try await mac.commands.execute(DeleteStatus(statusID: Self.onHold), as: .user)

        try await mac.waitForUpdate {
            await mac.store.receiveRemote(oldRecords.filter { $0.id.kind != .status }.map { .save($0) })
        }

        #expect(try await mac.commands.board("ORG") == Self.migrated)
        #expect(!(try await mac.commands.statusNames()).contains("On Hold"))
        #expect(try await mac.commands.statusName(of: "T-1") == "Backlog")
    }

    @Test func aTaskAnEarlierVersionMovedToAnotherProjectGetsAStatusOfThatProject() async throws {
        let mac = try await changedMac()
        let work = try await mac.commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        // It knows no sets, so it leaves the Task in the Status of ORG.
        var task = try await mac.commands.execute(GetTask(task: "ORG-3"), as: .user).task
        task.projectID = work.id
        task.key = TaskKey(prefix: "WORK", number: 1)

        try await mac.waitForUpdate { await mac.store.receiveRemote([.save(.task(task))]) }

        #expect(try await mac.commands.statusName(of: "WORK-1") == "In Progress")
    }

    // MARK: Changes before the first fetch

    @Test func aStatusTheUserRenamedBeforeTheFirstFetchLosesToTheOneInICloud() async throws {
        let mac = try await changedMac()
        let iPhone = Device(records: oldRecords)
        _ = try await iPhone.commands.execute(
            RenameStatus(statusID: try await iPhone.commands.status("Next", in: "ORG").id, name: "Later"), as: .user)

        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }

        #expect(try await iPhone.commands.statusNames("ORG") == (try await mac.commands.statusNames("ORG")))
    }

    /// The renaming is a change the user made; the deletion on the other device did not know of it.
    @Test func aStatusTheUserRenamedBeforeTheFirstFetchStaysWhenICloudHasNone() async throws {
        let mac = try await changedMac()
        let iPhone = Device(records: oldRecords)
        _ = try await iPhone.commands.execute(
            RenameStatus(statusID: try await iPhone.commands.status("On Hold", in: "ORG").id, name: "Paused"),
            as: .user)

        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }
        try await mac.waitForUpdate { await deliver(from: iPhone, to: mac) }

        #expect(try await iPhone.commands.statusNames("ORG").contains("Paused"))
        try await expectSame([iPhone, mac])
    }

    @Test func aCopyWithTasksIsNotDroppedAtTheFirstFetch() async throws {
        let mac = try await changedMac()
        let iPhone = Device(records: oldRecords)
        // Any change of the set saves its Statuses on this device, On Hold with them.
        _ = try await iPhone.commands.execute(
            CreateStatus(name: "Blocked", category: .started, projectKey: "ORG"), as: .user)
        _ = try await iPhone.commands.execute(
            CreateTask(title: "New", projectKey: "ORG", statusID: try await iPhone.commands
                .status("On Hold", in: "ORG").id), as: .user)

        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }

        #expect(try await iPhone.commands.statusNames("ORG").contains("Blocked"))
        #expect(try await iPhone.commands.board("ORG")["On Hold"] == ["New"])
        #expect(await iPhone.store.recordsToUpload().contains { $0.projectOfStatus == org.id && $0.name == "On Hold" })
    }

    @Test func aNewDeviceDropsTheCopiesOfAStatusDeletedElsewhereThatNothingUses() async throws {
        let mac = try await changedMac()
        let paused = try #require(oldRecords.first { $0.name == "Paused" })
        let iPhone = Device(records: oldRecords.filter { $0 != paused })
        _ = try await iPhone.commands.execute(
            CreateStatus(name: "Blocked", category: .started, projectKey: "ORG"), as: .user)

        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }

        #expect(try await iPhone.commands.statusNames("ORG")
            == ["Backlog", "Soon", "In Progress", "Review", "Blocked", "Testing", "Done", "Canceled"])
    }

    // MARK: Deleting a Project

    @Test func aProjectDeletedOnAnotherDeviceLeavesNoStatusesInWhateverOrderItsRecordsGo() async throws {
        let records = await (try await changedMac()).store.recordsToUpload().filter {
            $0.projectOfStatus == org.id || $0.id == TrackerRecord.project(org).id || $0.id.kind == .task
        }
        for order in [records, records.reversed()] {
            let iPhone = Device()
            await iPhone.store.receiveRemote(order.map { .save($0) })
            _ = try await iPhone.board()

            for record in order {
                try await iPhone.waitForUpdate {
                    await iPhone.store.receiveRemote([.delete(record.id)], isComplete: record == order.last)
                }
            }
            await finishSyncing(iPhone)

            #expect(try await iPhone.store.load().compactMap(\.projectOfStatus).isEmpty)
        }
    }
}

private extension TrackerRecord {
    var name: String? {
        switch self {
        case .status(let status): status.name
        case .task(let task): task.title
        default: nil
        }
    }
}
