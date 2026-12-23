import CloudKit
import Foundation
@testable import OrganaiserCloudKit
import OrganaiserCore
import Testing

/// The end of a sprint, which every device records by itself, in the CloudKit adapter's file.
struct SprintResultSyncTests {
    private let project = UUID()

    private func result(_ outcome: SprintOutcome, of task: Task.ID = UUID()) -> TrackerRecord {
        .sprintResult(SprintResult(
            number: 1, projectID: project, startDay: Day(year: 2026, month: 12, day: 14),
            endDay: Day(year: 2026, month: 12, day: 20), recordedAt: CloudKitRecordMapperTests.created,
            isInPoints: false, tasks: [SprintTask(id: task, amount: 1, outcome: outcome)]))
    }

    private func server(_ record: TrackerRecord) throws -> CKRecord {
        let ckRecord = CKRecord(
            recordType: CloudKitRecordMapper.schema(for: record.id.kind).recordType,
            recordID: CloudKitRecordMapper.recordID(for: record.id))
        try CloudKitRecordMapper.write(record, into: ckRecord)
        return ckRecord
    }

    @Test func whatAnotherDeviceRecordedFirstStays() throws {
        let mine = result(.rolledOver), theirs = result(.completed)
        #expect(mine.id == theirs.id)
        var file = SyncFile()
        // Nothing is sent before this device knows whether the server has it.
        #expect(file.store([.saveProvisional(mine)]).isEmpty)

        _ = try file.receive(try server(theirs), hasPendingSave: false)
        let settled = file.finishFetch()

        #expect(settled.pending.isEmpty)
        #expect(file.records[mine.id] == theirs)
    }

    @Test func aNewResultIsSentAfterTheNextFetchAndItsCorrectionAtOnce() throws {
        let mine = result(.rolledOver)
        let upload = CKSyncEngine.PendingRecordZoneChange.saveRecord(CloudKitRecordMapper.recordID(for: mine.id))
        var file = SyncFile()
        _ = file.store([.saveProvisional(mine)])
        #expect(file.finishFetch().pending == [upload])
        #expect(file.store([.save(result(.completed))]) == [upload])
    }

    @Test func rulesWaitForTheFirstFetchButNotForThatOfAResult() throws {
        var file = SyncFile()
        _ = file.store([.saveProvisional(.status(Status.defaults[0]))])
        #expect(!file.canRunAutomaticRules)
        _ = try file.receive(try server(.status(Status.defaults[0])), hasPendingSave: false)
        #expect(!file.canRunAutomaticRules)
        _ = file.finishFetch()
        #expect(file.canRunAutomaticRules)
        // Several sprints can end while the device is offline.
        _ = file.store([.saveProvisional(result(.rolledOver))])
        #expect(file.canRunAutomaticRules)
    }
}
