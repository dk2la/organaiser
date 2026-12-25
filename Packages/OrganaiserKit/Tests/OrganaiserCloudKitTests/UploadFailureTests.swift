import CloudKit
import Foundation
@testable import OrganaiserCloudKit
import OrganaiserCore
import Testing

/// What happens to a record CloudKit did not take.
struct UploadFailureTests {
    @Test func aRejectedBatchIsQueuedAgainInSmallerParts() {
        var file = SyncFile()
        let ids = (1...200).map { recordID("\($0)") }

        let outcome = file.uploadFailed(ids.map { ($0, CKError(.limitExceeded)) }, batchSize: 200)

        #expect(outcome.sendAgain == ids)
        #expect(outcome.batchLimit == 100)
        #expect(outcome.problem == nil)
        #expect(file.refused.isEmpty)
    }

    @Test func aSingleRecordThatIsTooLargeIsReportedInsteadOfSentForever() {
        var file = SyncFile()

        let outcome = file.uploadFailed([(recordID("1"), CKError(.limitExceeded))], batchSize: 1)

        #expect(outcome.sendAgain.isEmpty)
        #expect(outcome.problem?.message.contains("too large") == true)
        #expect(file.refused == ["task.1"])
    }

    @Test(arguments: [CKError.Code.invalidArguments, .serverRejectedRequest, .permissionFailure, .quotaExceeded])
    func aPermanentErrorIsShownAndTheRecordIsRememberedForTheNextSync(code: CKError.Code) throws {
        var file = SyncFile()

        let outcome = file.uploadFailed([(recordID("1"), CKError(code))], batchSize: 1)

        #expect(outcome.problem != nil)
        #expect(outcome.sendAgain.isEmpty)
        // Also after a restart.
        var restarted = try JSONDecoder().decode(SyncFile.self, from: JSONEncoder().encode(file))
        #expect(restarted.refused == ["task.1"])
        restarted.uploaded(recordID("1"))
        #expect(restarted.refused.isEmpty)
    }

    @Test(arguments: [CKError.Code.networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited,
                      .zoneBusy, .notAuthenticated, .accountTemporarilyUnavailable])
    func errorsTheEngineRetriesAreNotShown(code: CKError.Code) {
        var file = SyncFile()

        let outcome = file.uploadFailed([(recordID("1"), CKError(code))], batchSize: 1)

        #expect(outcome.problem == nil)
        #expect(file.refused.isEmpty)
        #expect(SyncProblem(fetchError: CKError(code)) == nil)
    }

    @Test func aRecordAnotherDeviceSavedFirstIsSentAgainOnTopOfItsVersion() throws {
        var file = SyncFile()
        let mine = TrackerRecord.status(Status(id: UUID(), name: "Mine", position: 1, category: .started))
        _ = file.store([.save(mine)])
        guard case .status(var theirs) = mine else { return }
        theirs.name = "Theirs"
        let conflict = CKError(.serverRecordChanged, userInfo: [
            CKRecordChangedErrorServerRecordKey: try CloudKitRecordMapper.makeCKRecord(for: .status(theirs))
        ])
        let id = CloudKitRecordMapper.recordID(for: mine.id)

        let outcome = file.uploadFailed([(id, conflict)], batchSize: 1)

        #expect(outcome.sendAgain == [id])
        #expect(outcome.reported.isEmpty)
        #expect(file.records[mine.id] == mine)
        #expect(file.systemFields[id.recordName] != nil)
    }

    @Test func aMissingZoneIsCreatedAndTheRecordSentAgain() {
        var file = SyncFile()

        let outcome = file.uploadFailed([(recordID("1"), CKError(.zoneNotFound))], batchSize: 1)

        #expect(outcome.needsZone)
        #expect(outcome.sendAgain == [recordID("1")])
        #expect(outcome.problem == nil)
    }

    @Test func aFullICloudStorageSaysWhatToDo() {
        var file = SyncFile()

        let outcome = file.uploadFailed([(recordID("1"), CKError(.quotaExceeded))], batchSize: 1)

        #expect(outcome.problem?.message.contains("iCloud storage is full") == true)
    }

    private func recordID(_ name: String) -> CKRecord.ID {
        CloudKitRecordMapper.recordID(for: TrackerRecordID(kind: .task, name: name))
    }
}
