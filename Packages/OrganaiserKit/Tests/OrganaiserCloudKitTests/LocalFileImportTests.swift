import Foundation
@testable import OrganaiserCloudKit
import OrganaiserCore
import Testing

/// The first build that syncs brings in the file of the builds that did not.
/// The device here has no iCloud account unless a test hands it records from iCloud.
struct LocalFileImportTests {
    private let folder = SyncFolder()

    @Test func everythingInTheLocalFileIsThereAtOnceWithoutAnICloudAccount() async throws {
        defer { folder.remove() }
        let capture = try await folder.addQueuedCapture()
        let old = folder.appWithoutSync()
        _ = try await old.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        let task = try await old.execute(CreateTask(title: "Old Task", projectKey: "WORK"), as: .user)
        let note = try await old.execute(CreateNote(title: "Old Note"), as: .user)
        let log = Set(try await old.execute(ListActivityLog(), as: .user).map(\.id))

        let app = folder.appWithSync().commands

        #expect(try await app.execute(GetTask(task: "WORK-1"), as: .user).task == task)
        #expect(try await app.execute(ListProjects(), as: .user).map(\.key) == ["WORK"])
        #expect(Set(try await app.execute(ListNotes(), as: .user).map(\.id)) == [note.id, capture.id])
        #expect(try await app.execute(ListCaptures(), as: .user) == [capture])
        #expect(Set(try await app.execute(ListActivityLog(), as: .user).map(\.id)) == log)
        #expect(try await app.execute(CreateTask(title: "New", projectKey: "WORK"), as: .user)
            .key.description == "WORK-2")
    }

    @Test func aTaskDeletedAfterTheImportDoesNotComeBackAfterARestart() async throws {
        defer { folder.remove() }
        _ = try await folder.appWithoutSync().execute(CreateTask(title: "Old Task"), as: .user)
        let app = folder.appWithSync().commands
        _ = try await app.execute(DeleteTask(task: "T-1"), as: .user)
        _ = try await app.execute(EmptyTrash(), as: .user)

        let restarted = folder.appWithSync().commands

        #expect(try await titles(in: restarted).isEmpty)
    }

    @Test func theImportIsSavedBeforeAnythingElseHappens() async throws {
        defer { folder.remove() }
        _ = try await folder.appWithoutSync().execute(CreateTask(title: "Old Task"), as: .user)
        _ = try await titles(in: folder.appWithSync().commands)
        try folder.makeLocalFileOld()
        try FileManager.default.removeItem(at: folder.localFile)

        #expect(try await titles(in: folder.appWithSync().commands) == ["Old Task"])
    }

    @Test func tasksRemovedWhenTheUserSignsOutOfICloudAreNotImportedAgain() async throws {
        defer { folder.remove() }
        _ = try await folder.appWithoutSync().execute(CreateTask(title: "Old Task"), as: .user)
        let store = folder.appWithSync().store
        #expect(try await store.load().contains { $0.id.kind == .task })
        try await store.sync(with: ICloud())

        try await store.signOut()

        #expect(try await titles(in: folder.appWithSync().commands).isEmpty)
    }

    @Test func theLocalFileStaysAsItWas() async throws {
        defer { folder.remove() }
        _ = try await folder.appWithoutSync().execute(CreateTask(title: "Old Task"), as: .user)
        let before = try #require(try FileTrackerStore.records(in: folder.localFile))

        _ = try await folder.appWithSync().commands.execute(EditTask(task: "T-1", title: "Changed"), as: .user)

        #expect(try FileTrackerStore.records(in: folder.localFile).map(Set.init) == Set(before))
    }

    @Test func theFileOfABuildThatWroteJSONStaysAsItWas() async throws {
        defer { folder.remove() }
        _ = try await folder.appWithoutSync().execute(CreateTask(title: "Old Task"), as: .user)
        try folder.makeLocalFileOld()
        let before = try Data(contentsOf: folder.localFile)

        _ = try await folder.appWithSync().commands.execute(EditTask(task: "T-1", title: "Changed"), as: .user)

        #expect(try Data(contentsOf: folder.localFile) == before)
    }

    @Test func anUnreadableLocalFileIsReportedLeftAloneAndTriedAgainAtTheNextLaunch() async throws {
        defer { folder.remove() }
        _ = try await folder.appWithoutSync().execute(CreateTask(title: "Old Task"), as: .user)
        try folder.makeLocalFileOld()
        let readable = try Data(contentsOf: folder.localFile)
        let damaged = Data("not json".utf8)
        try damaged.write(to: folder.localFile)

        let (app, store) = folder.appWithSync()
        _ = try await app.execute(CreateTask(title: "New Task"), as: .user)

        #expect(try await titles(in: app) == ["New Task"])
        #expect(await store.importProblem?.message.contains("Tracker.json") == true)
        #expect(try Data(contentsOf: folder.localFile) == damaged)

        try readable.write(to: folder.localFile)
        let (repaired, repairedStore) = folder.appWithSync(now: Date(timeIntervalSince1970: 1_900_000_000))
        #expect(try await Set(titles(in: repaired)) == ["Old Task", "New Task"])
        #expect(await repairedStore.importProblem == nil)
    }

    @Test func withoutALocalFileTheTrackerStartsEmptyAndWithoutAProblem() async throws {
        defer { folder.remove() }
        let (app, store) = folder.appWithSync()

        #expect(try await titles(in: app).isEmpty)
        #expect(await store.importProblem == nil)
    }

    private func titles(in app: CommandLayer) async throws -> [String] {
        try await app.execute(ListTasks(.board()), as: .user).groups.flatMap(\.tasks).map(\.title)
    }
}
