import Foundation
import OrganaiserCore
import Testing

/// Records the build before the update could not read, so it skipped them: Comments, Relations, and Activity log entries of
/// an automatic rule. The updated app gets them.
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
}
