import Foundation
import OrganaiserCore
import Testing

/// Relations and duplicates between two devices.
struct RelationSyncTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    /// Both devices know WORK-1 and WORK-2.
    private func devices() async throws -> (mac: Device, iPhone: Device) {
        let mac = Device(now: start)
        let iPhone = Device(now: start.addingTimeInterval(60))
        _ = try await mac.commands.execute(
            CreateProject(name: "Work", key: "WORK", starterTasks: ["One", "Two"]), as: .user)
        _ = try await iPhone.board()
        try await exchange(mac, iPhone)
        return (mac, iPhone)
    }

    private func exchange(_ source: Device, _ target: Device) async throws {
        try await target.waitForUpdate { await deliver(from: source, to: target) }
    }

    private func relations(_ device: Device, _ task: String) async throws -> [String] {
        try await device.commands.execute(GetTask(task: task), as: .user).outline
    }

    private func stored(_ device: Device) async -> (relations: [Relation], duplicates: [Status]) {
        let records = await device.store.recordsToUpload()
        return (
            records.compactMap { if case .relation(let relation) = $0 { relation } else { nil } },
            records.compactMap { if case .status(let status) = $0, status.isDuplicate { status } else { nil } })
    }

    @Test func theSameRelationMadeOnBothDevicesIsOne() async throws {
        let (mac, iPhone) = try await devices()
        _ = try await mac.commands.execute(
            AddRelation(task: "WORK-1", kind: .related, others: ["WORK-2"]), as: .user)
        _ = try await iPhone.commands.execute(
            AddRelation(task: "WORK-2", kind: .related, others: ["WORK-1"]), as: .user)
        _ = try await mac.commands.execute(
            AddRelation(task: "WORK-1", kind: .blocks, others: ["WORK-2"]), as: .user)
        _ = try await iPhone.commands.execute(
            AddRelation(task: "WORK-2", kind: .blockedBy, others: ["WORK-1"]), as: .user)

        try await exchange(mac, iPhone)
        try await exchange(iPhone, mac)

        for device in [mac, iPhone] {
            #expect(try await relations(device, "WORK-1") == ["blocks WORK-2", "related WORK-2"])
            #expect(await stored(device).relations.count == 2)
        }
        // Undone on one device although the other one made it last.
        let entries = try await mac.commands.execute(ListActivityLog(), as: .user)
        let entry = try #require(entries.first { $0.summary.contains("blocks") })
        try await mac.commands.execute(UndoChange(entryID: entry.id), as: .user)
        #expect(try await relations(mac, "WORK-1") == ["related WORK-2"])
    }

    @Test func theSameDuplicateMarkedOnBothDevicesIsOneWithOneStatus() async throws {
        let (mac, iPhone) = try await devices()
        for device in [mac, iPhone] {
            _ = try await device.commands.execute(
                AddRelation(task: "WORK-2", kind: .duplicateOf, others: ["WORK-1"]), as: .user)
        }
        #expect(await stored(mac).duplicates == stored(iPhone).duplicates)
        #expect(await stored(mac).relations == stored(iPhone).relations)

        try await exchange(mac, iPhone)
        try await exchange(iPhone, mac)

        for device in [mac, iPhone] {
            #expect(try await relations(device, "WORK-2") == ["duplicateOf WORK-1"])
            #expect(try await device.commands.statusName(of: "WORK-2") == "Duplicate")
            #expect(await stored(device).duplicates.count == 1)
        }
    }

    @Test func aRelationThatArrivesBeforeItsTaskShowsOnceTheTaskIsHere() async throws {
        let (mac, iPhone) = try await devices()
        _ = try await mac.commands.execute(CreateTask(title: "Three", projectKey: "WORK"), as: .user)
        _ = try await mac.commands.execute(
            AddRelation(task: "WORK-1", kind: .blockedBy, others: ["WORK-3"]), as: .user)
        let records = await mac.store.recordsToUpload()
        let isTask = { (record: TrackerRecord) in if case .task = record { true } else { false } }

        try await iPhone.waitForUpdate {
            await iPhone.store.receiveRemote(records.filter { !isTask($0) }.map { .save($0) })
        }
        #expect(try await relations(iPhone, "WORK-1").isEmpty)
        #expect(try await !iPhone.commands.execute(GetTask(task: "WORK-1"), as: .user).isBlocked)
        // Nothing here is broken by it, not even an undo.
        _ = try await iPhone.commands.execute(EditTask(task: "WORK-1", title: "Uno"), as: .user)
        _ = try await iPhone.commands.execute(UndoLastChange(), as: .user)

        try await iPhone.waitForUpdate {
            await iPhone.store.receiveRemote(records.filter(isTask).map { .save($0) })
        }
        #expect(try await relations(iPhone, "WORK-1") == ["blockedBy WORK-3"])
    }

    /// The Task arrives alone, or the other device removed the Status because it saw no Task in it.
    @Test func aDuplicateWithoutItsStatusGetsTheSameOneAgain() async throws {
        let (mac, iPhone) = try await devices()
        _ = try await mac.commands.execute(
            AddRelation(task: "WORK-2", kind: .duplicateOf, others: ["WORK-1"]), as: .user)
        let status = try #require(await stored(mac).duplicates.first)
        let records = await mac.store.recordsToUpload().filter { $0 != .status(status) }

        try await iPhone.waitForUpdate { await iPhone.store.receiveRemote(records.map { .save($0) }) }
        #expect(try await iPhone.commands.execute(GetTask(task: "WORK-2"), as: .user).status == status)

        try await mac.waitForUpdate { await mac.store.receiveRemote([.delete(TrackerRecord.status(status).id)]) }
        #expect(try await mac.commands.execute(GetTask(task: "WORK-2"), as: .user).status == status)
    }

    /// A build without sets of Statuses can put a Task of a Project into the Duplicate of another set.
    @Test func aTaskInTheDuplicateOfAnotherSetGetsItsOwn() async throws {
        let (mac, _) = try await devices()
        _ = try await mac.commands.execute(CreateTask(title: "Loose"), as: .user)
        _ = try await mac.commands.execute(
            AddRelation(task: "T-1", kind: .duplicateOf, others: ["WORK-1"]), as: .user)
        let shared = try #require(await stored(mac).duplicates.first)
        var task = try await mac.commands.execute(GetTask(task: "WORK-2"), as: .user).task
        task.statusID = shared.id
        let moved = task

        try await mac.waitForUpdate { await mac.store.receiveRemote([.save(.task(moved))]) }

        #expect(try await mac.commands.statusName(of: "WORK-2") == "Duplicate")
    }

    /// The Duplicate of a Project arrives before its other Statuses: that is not its set yet.
    @Test func aProjectWithOnlyADuplicateStillGetsItsStatuses() async throws {
        let (mac, _) = try await devices()
        _ = try await mac.commands.execute(
            AddRelation(task: "WORK-2", kind: .duplicateOf, others: ["WORK-1"]), as: .user)
        let records = await mac.store.recordsToUpload().filter { record in
            if case .status(let status) = record { status.projectID == nil || status.isDuplicate } else { true }
        }

        let iPhone = Device(records: records)

        #expect(try await iPhone.commands.statusNames("WORK")
            == ["Backlog", "To Do", "In Progress", "Done", "Canceled"])
        #expect(try await iPhone.commands.statusName(of: "WORK-2") == "Duplicate")
    }
}
