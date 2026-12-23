import CloudKit
import Foundation
@testable import OrganaiserCloudKit
import OrganaiserCore
import Testing

/// The app was updated: its sync file was written by a version that did not know every field.
struct RefetchTests {
    private let world = OldBuildWorld()

    // MARK: When

    @Test func aNewDeviceAndANormalStartFetchNothingAgain() async throws {
        defer { world.folder.remove() }
        let (app, store) = world.folder.appWithSync()
        _ = try await app.execute(CreateTask(title: "New"), as: .user)
        #expect(try await !store.file().needsRefetch)

        #expect(try await !world.folder.appWithSync().store.file().needsRefetch)
    }

    @Test func aFileThatDoesNotSayWhatItKnowsNeedsEverythingAgainUntilItIsHere() async throws {
        defer { world.folder.remove() }
        try await world.writeOldBuildFile()
        #expect(try await world.folder.appWithSync().store.file().needsRefetch)
        // An interrupted refetch: the app saved the file, and is started again.
        let (app, store) = world.folder.appWithSync()
        _ = try await app.execute(CreateNote(title: "Meanwhile"), as: .user)
        #expect(try await world.folder.appWithSync().store.file().needsRefetch)

        try await store.refetch(try await world.iCloud.load())

        #expect(try await !store.file().needsRefetch)
        #expect(try await !world.folder.appWithSync().store.file().needsRefetch)
    }

    @Test(arguments: ["Task.title", "Capture."])
    func aFieldOrARecordTypeTheFileDoesNotKnowNeedsEverythingAgain(unknown: String) throws {
        var json = try #require(try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(SyncFile())) as? [String: Any])
        let known = try #require(json["knownFields"] as? [String])
        json["knownFields"] = known.filter { !$0.hasPrefix(unknown) }

        let file = try JSONDecoder().decode(SyncFile.self, from: JSONSerialization.data(withJSONObject: json))

        #expect(file.needsRefetch)
    }

    /// An older version that opens the file stores records without the fields only the newer one knew.
    @Test func anOlderVersionForgetsWhatOnlyTheNewerOneKnew() throws {
        var json = try #require(try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(SyncFile())) as? [String: Any])
        json["knownFields"] = try #require(json["knownFields"] as? [String]) + ["Task.fromTheFuture"]

        let file = try JSONDecoder().decode(SyncFile.self, from: JSONSerialization.data(withJSONObject: json))

        #expect(!file.needsRefetch)
        #expect(!file.knownFields.contains("Task.fromTheFuture"))
    }

    @Test func theOldestFieldsAreFieldsThisVersionStillHas() {
        #expect(SyncFile.oldestFields.isSubset(of: CloudKitRecordMapper.knownFields))
        #expect(CloudKitRecordMapper.knownFields.subtracting(SyncFile.oldestFields)
            .isSuperset(of: ["Status.projectID", "Status.category", "Task.canceledAt"]))
    }

    @Test func everyEnvironmentHasItsOwnFileToBringUpToDate() async throws {
        defer { world.folder.remove() }
        try await world.writeOldBuildFile()
        let production = SyncFileOnDisk(
            url: world.folder.url.appending(path: CloudKitEnvironment.production.syncFileName), localFile: nil)
        try FileManager.default.copyItem(at: world.folder.syncFileOnDisk.url, to: production.url)

        try await world.folder.appWithSync().store.refetch(try await world.iCloud.load())

        #expect(try !world.folder.syncFileOnDisk.load().file.needsRefetch)
        #expect(try production.load().file.needsRefetch)
    }

    // MARK: What arrives

    @Test(arguments: [false, true])
    func theUpdatedAppGetsTheStatusesOfEveryProjectFromICloud(restartsInTheMiddle: Bool) async throws {
        defer { world.folder.remove() }
        try await world.writeOldBuildFile()
        var (app, store) = world.folder.appWithSync()
        // The Tasks are there meanwhile, and nothing goes up.
        #expect(try await world.titles(app) == ["Call", "Drop", "Plan", "Write"])
        #expect(try await store.recordsToUpload().isEmpty)
        if restartsInTheMiddle {
            _ = try await app.execute(CreateNote(title: "Meanwhile"), as: .user)
            (app, store) = world.folder.appWithSync()
            #expect(try await world.titles(app) == ["Call", "Drop", "Plan", "Write"])
        }

        try await world.refetch(store, app)

        for app in [app, world.folder.appWithSync().commands] {
            for key in ["WORK", "HOME", nil] {
                #expect(try await world.board(app, key) == (try await world.board(world.other, key)))
            }
            #expect(try await app.execute(GetTask(task: "WORK-2"), as: .user).task.canceledAt != nil)
        }
        try await expectOnlyICloudValuesToGoUp(store)
    }

    @Test func theEngineBringingAPartMeanwhileMigratesNothing() async throws {
        defer { world.folder.remove() }
        try await world.writeOldBuildFile()
        let (app, store) = world.folder.appWithSync()
        _ = try await app.execute(EditTask(task: "WORK-3", title: "Write it"), as: .user)
        let renamed = try await world.other.execute(
            RenameStatus(statusID: try await world.status("Next", world.other).id, name: "Soon"), as: .user)

        try await world.arriving(at: app) { try await store.fetch([.status(renamed)]) }

        #expect(try await world.titles(app) == ["Call", "Drop", "Plan", "Write it"])
        #expect(try await world.titles(app, "WORK") == ["Drop", "Plan", "Write it"])
        #expect(try await store.recordsToUpload().isEmpty)
        _ = try await world.other.execute(EditTask(task: "WORK-3", title: "Write it"), as: .user)
        try await world.refetch(store, app)
        #expect(try await world.board(app, "WORK") == (try await world.board(world.other, "WORK")))
        try await expectOnlyICloudValuesToGoUp(store)
    }

    @Test func whatTheEngineBroughtWhileTheRefetchRanIsNotUndone() async throws {
        defer { world.folder.remove() }
        try await world.writeOldBuildFile()
        let (app, store) = world.folder.appWithSync()
        let readEarlier = try await world.iCloud.load()
        let plan = try await world.other.execute(EditTask(task: "WORK-1", title: "Plan more"), as: .user)
        let gone = try await world.task("T-1", world.other)

        try await store.fetch([.task(plan)], isComplete: false)
        try await store.fetchDeletion(of: TrackerRecord.task(gone).id)
        try await world.arriving(at: app) { try await store.refetch(readEarlier) }

        #expect(try await world.titles(world.folder.appWithSync().commands) == ["Drop", "Plan more", "Write"])
    }

    // MARK: Changes on this device

    /// The older version saved the edit without the fields it did not know, and queued it.
    @Test func changesTheOldVersionHadNotUploadedGoUpWithWhatICloudHas() async throws {
        defer { world.folder.remove() }
        let status = try await world.status("Next", world.other)
        let task = try await world.task("WORK-2", world.other)
        let deleted = TrackerRecord.task(try await world.task("T-1", world.other)).id
        try await world.writeOldBuildFile { old in
            _ = try await old.execute(EditTask(task: "WORK-2", title: "Drop it"), as: .user)
            _ = try await old.execute(RenameStatus(statusID: status.id, name: "Soon"), as: .user)
            _ = try await old.execute(DeleteTask(task: "T-1"), as: .user)
            _ = try await old.execute(EmptyTrash(), as: .user)
            _ = try await old.execute(CreateTask(title: "Only here"), as: .user)
        }
        let (app, store) = world.folder.appWithSync(
            queue: [TrackerRecord.status(status).id, TrackerRecord.task(task).id, deleted])
        _ = try await world.titles(app)
        #expect(try await store.recordsToUpload().isEmpty)

        try await world.refetch(store, app)

        var expectedTask = task, expectedStatus = status
        expectedTask.title = "Drop it"
        expectedStatus.name = "Soon"
        let uploads = Set(try await store.recordsToUpload())
        #expect(uploads.contains(.task(expectedTask)))
        #expect(uploads.contains(.status(expectedStatus)))
        #expect(try await store.deletionsToUpload() == [deleted])
        #expect(try await world.titles(app) == ["Drop it", "Only here", "Plan", "Write"])
        #expect(uploads.contains { if case .task(let task) = $0 { task.title == "Only here" } else { false } })
    }

    @Test(arguments: [false, true])
    func changesMadeWhileWaitingEndUpInTheRealStatuses(restarts: Bool) async throws {
        defer { world.folder.remove() }
        try await world.writeOldBuildFile()
        var (app, store) = world.folder.appWithSync()
        // Plan is in Next; Write is in Review.
        _ = try await app.execute(EditTask(task: "WORK-1", title: "Plan it"), as: .user)
        _ = try await app.execute(
            MoveTask(task: "WORK-3", statusID: try await world.status("Next", app).id), as: .user)
        _ = try await app.execute(
            RenameStatus(statusID: try await world.status("Review", app).id, name: "Check"), as: .user)
        _ = try await app.execute(EditTask(task: "WORK-2", title: "Drop it"), as: .user)
        _ = try await app.execute(CreateTask(title: "New", projectKey: "WORK"), as: .user)
        if restarts { (app, store) = world.folder.appWithSync() }
        #expect(try await world.titles(app) == ["Call", "Drop it", "New", "Plan it", "Write"])
        #expect(try await store.recordsToUpload().isEmpty)

        try await world.refetch(store, app)

        for app in [app, world.folder.appWithSync().commands] {
            #expect(try await world.board(app, "WORK") == [
                "Backlog": ["New"], "Next": ["Plan it", "Write"], "In Progress": [], "Check": [], "Done": [],
                "Canceled": ["Drop it"]
            ])
            #expect(try await world.board(app, "HOME") == (try await world.board(world.other, "HOME")))
        }
        let review = try await world.status("Review", world.other)
        let uploads = try await store.recordsToUpload()
        #expect(uploads.compactMap { if case .status(let status) = $0 { status } else { nil } } == [
            Status(id: review.id, name: "Check", position: review.position, category: review.category,
                   projectID: review.projectID)
        ])
        let dropped = try await world.task("WORK-2", world.other)
        #expect(uploads.contains { record in
            guard case .task(let task) = record else { return false }
            return task.id == dropped.id && task.canceledAt == dropped.canceledAt && task.statusID == dropped.statusID
        })
    }

    @Test func aTaskCanceledWhileWaitingStaysCanceled() async throws {
        defer { world.folder.remove() }
        try await world.writeOldBuildFile()
        let (app, store) = world.folder.appWithSync()
        let canceled = try await app.execute(MoveTask(task: "WORK-1", category: .canceled), as: .user)

        try await world.refetch(store, app)

        #expect(try await world.task("WORK-1", app).canceledAt == canceled.canceledAt)
        #expect(try await world.board(app, "WORK")["Canceled"] == ["Drop", "Plan"])
    }

    @Test func aStatusDeletedWhileWaitingIsDeletedInICloud() async throws {
        defer { world.folder.remove() }
        try await world.writeOldBuildFile()
        let (app, store) = world.folder.appWithSync()
        let review = try await world.status("Review", world.other)
        _ = try await app.execute(DeleteStatus(statusID: try await world.status("Review", app).id), as: .user)

        try await world.refetch(store, app)

        #expect(try await world.statusNames(app, "WORK") == ["Backlog", "Next", "In Progress", "Done", "Canceled"])
        #expect(try await world.titles(app) == ["Call", "Drop", "Plan", "Write"])
        // The copy it was deleted as goes too: iCloud never had it.
        #expect(try await store.deletionsToUpload().contains(TrackerRecord.status(review).id))
    }

    @Test(arguments: [EditTask.name, MoveTask.name])
    func aChangeMadeWhileWaitingCanStillBeUndone(command: String) async throws {
        defer { world.folder.remove() }
        try await world.writeOldBuildFile()
        let (app, store) = world.folder.appWithSync()
        if command == EditTask.name {
            _ = try await app.execute(EditTask(task: "WORK-1", title: "Plan it"), as: .user)
        } else {
            _ = try await app.execute(
                MoveTask(task: "WORK-1", statusID: try await world.status("Review", app).id), as: .user)
        }
        try await world.refetch(store, app)
        let entry = try #require(try await app.execute(ListActivityLog(), as: .user)
            .first { $0.commandName == command })

        _ = try await app.execute(UndoChange(entryID: entry.id), as: .user)

        #expect(try await world.board(app, "WORK") == (try await world.board(world.other, "WORK")))
    }

    // MARK: Import and account

    @Test func theLocalFileIsImportedOnceAndICloudWins() async throws {
        defer { world.folder.remove() }
        try await world.writeOldBuildFile(imported: false)
        _ = try await world.folder.appWithoutSync().execute(CreateTask(title: "Before sync"), as: .user)
        let (app, store) = world.folder.appWithSync()
        // T-1 is taken by a Task from iCloud; that is settled once everything is here.
        #expect(try await world.titles(app) == ["Before sync", "Call", "Drop", "Plan", "Write"])

        try await world.refetch(store, app)

        #expect(try await store.file().hasImportedLocalFile)
        #expect(try await world.titles(app) == ["Before sync", "Call", "Drop", "Plan", "Write"])
        #expect(try await world.board(app, "WORK") == (try await world.board(world.other, "WORK")))
        let imported = try #require(try await app.execute(ListTasks(.board()), as: .user).groups.flatMap(\.tasks)
            .first { $0.title == "Before sync" })
        _ = try await app.execute(DeleteTask(task: imported.id.uuidString), as: .user)
        _ = try await app.execute(EmptyTrash(), as: .user)
        #expect(try await world.titles(world.folder.appWithSync().commands) == ["Call", "Drop", "Plan", "Write"])
    }

    @Test func afterSigningOutNothingIsMissing() async throws {
        defer { world.folder.remove() }
        try await world.writeOldBuildFile()
        let store = world.folder.appWithSync().store

        try await store.signOut()

        #expect(try await !store.file().needsRefetch)
    }

    /// Task key counters aside, what goes up is what iCloud has.
    private func expectOnlyICloudValuesToGoUp(_ store: EnginelessStore) async throws {
        let iCloud = Set(try await world.iCloud.load())
        let uploads = try await store.recordsToUpload().filter {
            if case .note = $0 { return false }
            return ![.taskKeyCounter, .activityEntry].contains($0.id.kind)
        }
        #expect(iCloud.isSuperset(of: uploads))
        #expect(try await store.deletionsToUpload().isEmpty)
    }
}
