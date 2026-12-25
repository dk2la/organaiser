import CloudKit
import Foundation
@testable import OrganaiserCloudKit
@testable import OrganaiserCore
import Testing

/// Issues on GitHub that Tasks follow.
extension CloudKitRecordMapperTests {
    /// Its new issues and those from before become Tasks.
    static let repository: ConnectedRepository = {
        var repository = ConnectedRepository(GitHubRepository(owner: "dk2la", name: "site"), to: UUID(), at: created)
        repository.commitsSince = created
        repository.issuesSince = created
        repository.includesOlderIssues = true
        repository.gitHubID = 1_296_269
        return repository
    }()

    /// Every field is set.
    static let gitHubIssue: GitHubIssueLink = {
        let json = """
            {"id":"\(UUID())","taskID":"\(UUID())","itemID":"5007","repository":"dk2la/organaiser","number":7,
            "address":"https://github.com/dk2la/organaiser/issues/7","title":"Bug","descriptionDigest":"abc",
            "state":"completed","labels":["bug","ui"],"parent":"dk2la/organaiser#5","isParentSet":true,
            "comments":{"1":1800000060},"statusBeforeClosing":"\(UUID())","updatedAt":7}
            """
        // The JSON is complete.
        // swiftlint:disable:next force_try
        return try! JSONDecoder().decode(GitHubIssueLink.self, from: Data(json.utf8))
    }()

    @Test func anIssueKeepsAStateThatOnlyALaterVersionKnows() throws {
        let ckRecord = try CloudKitRecordMapper.makeCKRecord(for: .gitHubIssue(Self.gitHubIssue))
        #expect(ckRecord.allKeys().count == 15)
        ckRecord["state"] = "waiting"
        let read = try CloudKitRecordMapper.trackerRecord(from: ckRecord)
        try CloudKitRecordMapper.write(read, into: ckRecord)
        #expect(ckRecord["state"] as? String == "waiting")
    }
}
