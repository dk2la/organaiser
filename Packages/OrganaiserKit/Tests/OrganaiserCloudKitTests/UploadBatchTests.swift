import CloudKit
@testable import OrganaiserCloudKit
import OrganaiserCore
import Testing

struct UploadBatchTests {
    @Test func theLimitRecoversOnceABatchWasSent() {
        var limit = UploadBatch.limit(after: UploadBatch.recordLimit, rejected: 1, hasSent: false)
        #expect(limit == 1)
        limit = UploadBatch.limit(after: limit, rejected: nil, hasSent: false)
        #expect(limit == 1)
        for _ in 1...10 { limit = UploadBatch.limit(after: limit, rejected: nil, hasSent: true) }
        #expect(limit == UploadBatch.recordLimit)
    }

    @Test func aLargeUploadIsSplitIntoBatchesWithinTheCloudKitLimit() async throws {
        var pending = (1...620).map { save(.activityEntry, "\($0)") } + (1...30).map { delete(.task, "\($0)") }
        var sent: [CKRecord.ID] = []
        var sizes: [Int] = []

        while !pending.isEmpty {
            let chosen = UploadBatch.next(from: pending, limit: UploadBatch.recordLimit)
            let batch = try #require(await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: chosen) { id in
                CKRecord(recordType: "Test", recordID: id)
            })
            let ids = batch.recordsToSave.map(\.recordID) + batch.recordIDsToDelete
            sizes.append(ids.count)
            sent += ids
            pending.removeAll { ids.contains(UploadBatch.recordID(of: $0)) }
        }

        #expect(sizes.allSatisfy { $0 <= 250 })
        #expect(sent.count == 650)
        #expect(Set(sent).count == 650)
    }

    @Test func statusesAndProjectsGoBeforeTheTasksThatReferToThemAndDeletionsGoLast() {
        let pending = [
            delete(.status, "old"), save(.comment, "c"), save(.activityEntry, "a"), save(.task, "t"),
            save(.label, "l"), save(.project, "p"), save(.status, "s")
        ]

        let chosen = UploadBatch.next(from: pending, limit: 10)

        #expect(chosen.map { UploadBatch.recordID(of: $0).recordName }
            == ["status.s", "project.p", "label.l", "task.t", "comment.c", "activityEntry.a", "status.old"])
        #expect(UploadBatch.next(from: pending, limit: 2) == Array(chosen.prefix(2)))
    }

    @Test func aBatchCloudKitFindsTooLargeIsSentAgainInHalvesUntilASingleRecordIsLeft() {
        #expect(UploadBatch.limit(afterRejecting: 250) == 125)
        #expect(UploadBatch.limit(afterRejecting: 3) == 1)
        #expect(UploadBatch.limit(afterRejecting: 1) == nil)
    }

    private func save(_ kind: TrackerRecordID.Kind, _ name: String) -> CKSyncEngine.PendingRecordZoneChange {
        .saveRecord(CloudKitRecordMapper.recordID(for: TrackerRecordID(kind: kind, name: name)))
    }

    private func delete(_ kind: TrackerRecordID.Kind, _ name: String) -> CKSyncEngine.PendingRecordZoneChange {
        .deleteRecord(CloudKitRecordMapper.recordID(for: TrackerRecordID(kind: kind, name: name)))
    }
}
