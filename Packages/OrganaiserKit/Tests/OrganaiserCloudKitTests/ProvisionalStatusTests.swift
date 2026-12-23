import CloudKit
import Foundation
@testable import OrganaiserCloudKit
import OrganaiserCore
import Testing

/// The default Statuses a new device adds by itself, in the CloudKit adapter's file.
struct ProvisionalStatusTests {
    private let toDo = Status.defaults[1]
    private let newDevice: SyncFile = {
        var file = SyncFile()
        _ = file.store(Status.defaults.map { .saveProvisional(.status($0)) })
        return file
    }()

    @Test func provisionalStatusesAreNotQueuedForUpload() throws {
        var file = SyncFile()

        let pending = file.store(Status.defaults.map { .saveProvisional(.status($0)) })

        #expect(pending.isEmpty)
        #expect(file.records.count == 5)
        #expect(file.provisional.awaitsFetch)
    }

    @Test func aProvisionalStatusNeverReplacesAStoredOne() throws {
        var file = SyncFile()
        var renamed = toDo
        renamed.name = "Next"
        _ = try file.receive(server(renamed), hasPendingSave: false)

        _ = file.store([.saveProvisional(.status(toDo))])

        #expect(file.records[TrackerRecord.status(toDo).id] == .status(renamed))
    }

    @Test func theServersStatusWinsAlsoWhenTheUserRenamedTheProvisionalOne() throws {
        var file = newDevice
        var mine = toDo
        mine.name = "Soon"
        #expect(file.store([.save(.status(mine))]).isEmpty)
        var theirs = toDo
        theirs.name = "Next"

        let kept = try file.receive(server(theirs), hasPendingSave: false)

        #expect(kept == .status(theirs))
        #expect(file.records[TrackerRecord.status(toDo).id] == .status(theirs))
    }

    @Test func theFirstCompleteFetchDropsDefaultsTheServerReplaced() throws {
        var file = newDevice
        let next = Status(id: UUID(), name: "Next", position: 1, category: .unstarted)
        _ = try file.receive(server(next), hasPendingSave: false)
        for status in Status.defaults where status.name != "To Do" {
            _ = try file.receive(server(status), hasPendingSave: false)
        }
        // The app was closed in the middle of the fetch.
        file = try JSONDecoder().decode(SyncFile.self, from: JSONEncoder().encode(file))

        let settled = file.finishFetch()

        #expect(settled.dropped == [TrackerRecord.status(toDo).id])
        #expect(settled.pending.isEmpty)
        #expect(file.records.count == 5)
        #expect(!file.provisional.awaitsFetch)
    }

    @Test func aDefaultIsKeptAndUploadedWhenItsCategoryHasNoStatusOnTheServer() throws {
        var file = newDevice
        // A server that an earlier version filled: no Canceled.
        for status in Status.defaults.dropLast() { _ = try file.receive(server(status), hasPendingSave: false) }

        let settled = file.finishFetch()

        #expect(settled.dropped.isEmpty)
        #expect(settled.pending == [
            .saveRecord(CloudKitRecordMapper.recordID(for: TrackerRecord.status(Status.defaults[4]).id))
        ])
    }

    /// The reserved Status counts as Canceled, but the set still needs a Canceled one.
    @Test func theServersDuplicateDoesNotReplaceCanceled() async throws {
        var file = newDevice
        let duplicate = try await duplicateStatus()
        for status in Status.defaults.dropLast() + [duplicate] {
            _ = try file.receive(server(status), hasPendingSave: false)
        }

        #expect(file.finishFetch().dropped.isEmpty)
        #expect(file.records[TrackerRecord.status(Status.defaults[4]).id] != nil)
    }

    @Test func anImportedDuplicateStaysAlthoughTheServerHasCanceled() async throws {
        var file = SyncFile()
        let duplicate = try await duplicateStatus()
        _ = file.store([.saveProvisional(.status(duplicate))])
        for status in Status.defaults { _ = try file.receive(server(status), hasPendingSave: false) }

        #expect(file.finishFetch().dropped.isEmpty)
    }

    /// The Status of a Task that was marked as a duplicate.
    private func duplicateStatus() async throws -> Status {
        let commands = CommandLayer(store: InMemoryTrackerStore(), clock: FixedWallClock(now: Date()))
        for title in ["One", "Two"] { _ = try await commands.execute(CreateTask(title: title), as: .user) }
        _ = try await commands.execute(AddRelation(task: "T-2", kind: .duplicateOf, others: ["T-1"]), as: .user)
        return try await commands.execute(GetTask(task: "T-2"), as: .user).status
    }

    @Test func theDefaultsAreUploadedWhenTheServerHasNoStatuses() throws {
        var file = newDevice

        let settled = file.finishFetch()

        #expect(settled.dropped.isEmpty)
        #expect(Set(settled.pending) == Set(Status.defaults.map {
            .saveRecord(CloudKitRecordMapper.recordID(for: TrackerRecord.status($0).id))
        }))
    }

    @Test func whenTwoNewDevicesUploadTheirDefaultsAtTheSameTimeTheServersCopyWins() throws {
        var file = newDevice
        _ = file.finishFetch()
        var theirs = toDo
        theirs.name = "Next"

        let kept = try file.receive(server(theirs), hasPendingSave: true)

        #expect(kept == .status(theirs))
    }

    @Test func aStatusTheUserChangedAfterTheFirstFetchIsUploaded() throws {
        var file = newDevice
        _ = file.finishFetch()
        var mine = toDo
        mine.name = "Soon"

        #expect(file.store([.save(.status(mine))]).count == 1)
        #expect(try file.receive(server(toDo), hasPendingSave: true) == .status(mine))
    }

    @Test func aStatusThisVersionCannotReadIsNotTakenForADeletedOne() throws {
        var file = newDevice
        let unreadable = server(toDo)
        unreadable["position"] = "written by a newer version" as NSString
        #expect(throws: (any Error).self) { try file.receive(unreadable, hasPendingSave: false) }

        let settled = file.finishFetch()

        let id = TrackerRecord.status(toDo).id
        #expect(!settled.dropped.contains(id))
        #expect(!settled.pending.contains(.saveRecord(CloudKitRecordMapper.recordID(for: id))))
        // Tasks in Statuses this version cannot read must not move to Backlog.
        #expect(!file.hasEverything)
        _ = try file.receive(server(toDo), hasPendingSave: false)
        #expect(file.hasEverything)
    }

    @Test func aFileWrittenBeforeProvisionalRecordsExistedStillLoads() throws {
        let old = Data(#"{"records": [], "systemFields": {}}"#.utf8)

        let file = try JSONDecoder().decode(SyncFile.self, from: old)

        #expect(!file.provisional.awaitsFetch)
        #expect(file.refused.isEmpty)
    }

    @Test func developmentAndProductionUseSeparateFiles() throws {
        #expect(CloudKitEnvironment.development.syncFileName == "Tracker-CloudKit.json")
        #expect(CloudKitEnvironment.production.syncFileName == "Tracker-CloudKit-Production.json")
    }

    private func server(_ status: Status) -> CKRecord {
        // swiftlint:disable:next force_try
        try! CloudKitRecordMapper.makeCKRecord(for: .status(status))
    }
}
