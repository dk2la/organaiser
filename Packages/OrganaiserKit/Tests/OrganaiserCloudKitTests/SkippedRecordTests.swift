import CloudKit
import Foundation
@testable import OrganaiserCloudKit
import OrganaiserCore
import Testing

/// Records the build before the update could not read, so it skipped them: Comments, Relations, labels, and
/// Activity log entries of an automatic rule or with a label. The updated app gets them.
struct SkippedRecordTests {
    private let world = OldBuildWorld()

    @Test func theUpdatedAppGetsCommentsAndAutomaticChanges() async throws {
        defer { world.folder.remove() }
        try await world.writeOldBuildFile()
        let comment = try await world.other.execute(
            CreateComment(task: "WORK-1", text: "Soon"), as: .agent(name: "Claude"))
        let relations = try await world.other.execute(
            AddRelation(task: "WORK-1", kind: .blocks, others: ["T-1"]), as: .user)
        _ = try await world.other.execute(
            MoveTask(task: "WORK-1", category: .started), as: .automatic(rule: .sprintRollover))
        let (app, store) = world.folder.appWithSync()
        #expect(try await app.execute(ListComments(task: "WORK-1"), as: .user).isEmpty)
        #expect(try await app.execute(ListActivityLog(actor: .automatic), as: .user).isEmpty)

        try await world.refetch(store, app)

        for app in [app, world.folder.appWithSync().commands] {
            #expect(try await app.execute(ListComments(task: "WORK-1"), as: .user) == [comment])
            #expect(try await app.execute(GetTask(task: "WORK-1"), as: .user).relations == relations)
            #expect(try await app.execute(ListActivityLog(actor: .automatic), as: .user).map(\.actor)
                == [.automatic(rule: .sprintRollover)])
        }
    }

    @Test func theUpdatedAppGetsLabelsAndTheLogEntriesWithThem() async throws {
        defer { world.folder.remove() }
        try await world.writeOldBuildFile()
        let label = try await world.other.execute(
            CreateLabel(name: "Bug", color: .red, projectKey: "WORK"), as: .agent(name: "Claude"))
        _ = try await world.other.execute(
            UpdateTasks([TaskUpdate(task: "WORK-1", fields: TaskFields(labels: ["Bug"]))]), as: .user)
        let expected = try await world.other.execute(ListActivityLog(), as: .user).prefix(2).map(\.id)
        let (app, store) = world.folder.appWithSync()
        #expect(try await app.execute(ListLabels(), as: .user).isEmpty)

        try await world.refetch(store, app)

        for app in [app, world.folder.appWithSync().commands] {
            #expect(try await app.execute(GetTask(task: "WORK-1"), as: .user).labels == [label])
            #expect(Set(try await app.execute(ListActivityLog(), as: .user).map(\.id)).isSuperset(of: expected))
        }
    }

    /// A build must not take an entry for something else because it does not know a kind of record in it: undoing
    /// it would then do only a part. To a build without labels, "label" is such a kind.
    @Test func aLogEntryWithAKindOfRecordTheBuildDoesNotKnowIsSkippedAsAWhole() async throws {
        _ = try await world.other.execute(CreateLabel(name: "Bug"), as: .user)
        let entry = try #require(try await world.other.execute(ListActivityLog(), as: .user).first)
        let ckRecord = try CloudKitRecordMapper.makeCKRecord(for: .activityEntry(entry))
        let changes = try #require(ckRecord["changes"] as? String)
        #expect(changes.contains(#"{"label":"#))
        ckRecord["changes"] = changes.replacingOccurrences(of: #"{"label":"#, with: #"{"later":"#) as NSString

        var file = SyncFile()
        #expect(throws: (any Error).self) { try file.receive(ckRecord, hasPendingSave: false) }

        #expect(file.records.isEmpty)
        #expect(file.unreadable == [TrackerRecord.activityEntry(entry).id])
    }
}
