import CloudKit
import OrganaiserCore

/// Chooses which waiting changes go into one upload.
enum UploadBatch {
    /// CloudKit's limit for one batch of the sync engine.
    static let recordLimit = 250

    /// The next changes to send, at most `limit`. Records others refer to go first (a Status before the
    /// Tasks in it) and deletions last, so another device that fetches in between sees no Task without
    /// its Status.
    static func next(
        from pending: [CKSyncEngine.PendingRecordZoneChange], limit: Int
    ) -> [CKSyncEngine.PendingRecordZoneChange] {
        let ordered = pending.enumerated().sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }
        return ordered.prefix(limit).map(\.element)
    }

    /// The limit for the next try after CloudKit found a batch of `count` records too large;
    /// nil when it was a single record, which cannot be split.
    static func limit(afterRejecting count: Int) -> Int? {
        count > 1 ? count / 2 : nil
    }

    /// The limit for the next batch: `rejected` when the last one was too large, and otherwise higher again, since the
    /// records that made it too large may be sent.
    static func limit(after current: Int, rejected: Int?, hasSent: Bool) -> Int {
        if let rejected { return min(current, rejected) }
        return hasSent ? min(recordLimit, current * 2) : current
    }

    static func recordID(of change: CKSyncEngine.PendingRecordZoneChange) -> CKRecord.ID {
        switch change {
        case .saveRecord(let id), .deleteRecord(let id): id
        @unknown default: preconditionFailure("Unknown pending change")
        }
    }
}

private extension CKSyncEngine.PendingRecordZoneChange {
    var rank: Int {
        guard case .saveRecord(let recordID) = self else { return 5 }
        return switch CloudKitRecordMapper.trackerRecordID(for: recordID)?.kind {
        case .status: 0
        case .project, .taskKeyCounter: 1
        case .note, .label, .epic, .milestone, .sprintPlan, .sprintResult, .connectedAgent,
             .repository, .statusRule: 2
        case .task, .capture: 3
        case .comment, .relation, .gitHubLink, .gitHubLinkRemoval, .gitHubIssue, .savedView, .taskDraft,
             .activityEntry, nil: 4
        }
    }
}
