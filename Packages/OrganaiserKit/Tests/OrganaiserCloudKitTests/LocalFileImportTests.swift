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
        let old = folder.appWithoutSync()
        _ = try await old.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        let task = try await old.execute(CreateTask(title: "Old Task", projectKey: "WORK"), as: .user)
        let note = try await old.execute(CreateNote(title: "Old Note"), as: .user)
        let capture = try await old.execute(QueueCapture(capture: UUID()), as: .user)
        let log = Set(try await old.execute(ListActivityLog(), as: .user).map(\.id))

        let app = folder.appWithSync().commands

        #expect(try await app.execute(GetTask(task: "WORK-1"), as: .user).task == task)
        #expect(try await app.execute(ListProjects(), as: .user).map(\.key) == ["WORK"])
        #expect(try await app.execute(ListNotes(), as: .user).map(\.id) == [note.id])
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
        try FileManager.default.removeItem(at: folder.localFile)

        #expect(try await titles(in: folder.appWithSync().commands) == ["Old Task"])
    }

    @Test func tasksRemovedWhenTheUserSignsOutOfICloudAreNotImportedAgain() async throws {
        defer { folder.remove() }
        _ = try await folder.appWithoutSync().execute(CreateTask(title: "Old Task"), as: .user)
        let store = folder.appWithSync().store
        #expect(try await store.load().contains { $0.id.kind == .task })

        try await store.signOut()

        #expect(try await titles(in: folder.appWithSync().commands).isEmpty)
    }

    @Test func theLocalFileStaysAsItWas() async throws {
        defer { folder.remove() }
        _ = try await folder.appWithoutSync().execute(CreateTask(title: "Old Task"), as: .user)
        let before = try Data(contentsOf: folder.localFile)

        _ = try await folder.appWithSync().commands.execute(EditTask(task: "T-1", title: "Changed"), as: .user)

        #expect(try Data(contentsOf: folder.localFile) == before)
    }

    @Test func anUnreadableLocalFileIsReportedLeftAloneAndTriedAgainAtTheNextLaunch() async throws {
        defer { folder.remove() }
        _ = try await folder.appWithoutSync().execute(CreateTask(title: "Old Task"), as: .user)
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
        try await app.execute(ListBoard(), as: .user).columns.flatMap(\.tasks).map(\.title)
    }
}

/// The imported records meet those another device already put into iCloud.
struct ImportMeetsICloudTests {
    private let folder = SyncFolder()
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func theStatusesInICloudWinOverTheImportedDefaultStatuses() async throws {
        defer { folder.remove() }
        let old = folder.appWithoutSync()
        let toDo = Status.defaults[1], onHold = Status.defaults[3]
        _ = try await old.execute(RenameStatus(statusID: toDo.id, name: "Mac To Do"), as: .user)
        let review = try await old.execute(CreateStatus(name: "Review"), as: .user)
        _ = try await old.execute(CreateTask(title: "Waiting", statusID: onHold.id), as: .user)
        _ = try await old.execute(CreateTask(title: "Reviewed", statusID: review.id), as: .user)
        let iPhone = CommandLayer(store: InMemoryTrackerStore(), clock: FixedWallClock(now: start))
        _ = try await iPhone.execute(RenameStatus(statusID: toDo.id, name: "Next"), as: .user)
        _ = try await iPhone.execute(DeleteStatus(statusID: onHold.id), as: .user)
        let (mac, store) = folder.appWithSync()
        _ = try await mac.execute(ListBoard(), as: .user)

        try await fetch(try await iPhone.execute(ListStatuses(), as: .user).map { .status($0) }, to: store, of: mac)

        let columns = try await mac.execute(ListBoard(), as: .user).columns
        #expect(Set(columns.map(\.status.name)) == ["Backlog", "Next", "In Progress", "Review", "Done"])
        #expect(columns.first { $0.status.name == "Review" }?.tasks.map(\.title) == ["Reviewed"])
        // Its Status was deleted on the iPhone.
        #expect(columns.first { $0.status.name == "Backlog" }?.tasks.map(\.title) == ["Waiting"])
    }

    @Test func importedStatusesKeepTheirNamesWhenICloudIsEmpty() async throws {
        defer { folder.remove() }
        let old = folder.appWithoutSync()
        _ = try await old.execute(RenameStatus(statusID: Status.defaults[1].id, name: "Next"), as: .user)
        let (mac, store) = folder.appWithSync()
        let before = try await mac.execute(ListStatuses(), as: .user)

        try await fetch([], to: store, of: mac)

        #expect(before.map(\.name) == ["Backlog", "Next", "In Progress", "On Hold", "Done"])
        #expect(try await mac.execute(ListStatuses(), as: .user) == before)
    }

    /// The earlier Task keeps the key, wherever it was made; the later one is found by its new key.
    @Test(arguments: [(iPhoneIsLater: true, ["Mac": "T-1", "iPhone": "T-3", "Mac 2": "T-2"]),
                      (iPhoneIsLater: false, ["Mac": "T-3", "iPhone": "T-1", "Mac 2": "T-2"])])
    func anImportedTaskAndOneInICloudWithTheSameKeyGetDifferentKeys(
        iPhoneIsLater: Bool, expected: [String: String]
    ) async throws {
        defer { folder.remove() }
        let old = folder.appWithoutSync(now: start)
        _ = try await old.execute(CreateTask(title: "Mac"), as: .user)
        _ = try await old.execute(CreateTask(title: "Mac 2"), as: .user)
        let iPhone = InMemoryTrackerStore()
        let iPhoneTime = start.addingTimeInterval(iPhoneIsLater ? 60 : -60)
        _ = try await CommandLayer(store: iPhone, clock: FixedWallClock(now: iPhoneTime))
            .execute(CreateTask(title: "iPhone"), as: .user)
        let (mac, store) = folder.appWithSync()
        _ = try await mac.execute(ListBoard(), as: .user)

        try await fetch(try await iPhone.load(), to: store, of: mac)

        for app in [mac, folder.appWithSync().commands] {
            let tasks = try await app.execute(ListBoard(), as: .user).columns.flatMap(\.tasks)
            #expect(Dictionary(uniqueKeysWithValues: tasks.map { ($0.title, $0.key.description) }) == expected)
            #expect(tasks.first { $0.key.description == "T-3" }?.aliases?.map(\.description) == ["T-1"])
        }
        #expect(try await mac.execute(CreateTask(title: "Next"), as: .user).key.description == "T-4")
    }

    @Test func theImportDoesNotReplaceWhatTheSyncFileAlreadyHolds() async throws {
        defer { folder.remove() }
        // A development build synced before builds could import; the local file has an older copy.
        _ = try await folder.appWithoutSync().execute(CreateTask(title: "Old title"), as: .user)
        var records = try #require(try FileTrackerStore.records(in: folder.localFile))
        for index in records.indices {
            guard case .task(var task) = records[index] else { continue }
            task.title = "New title"
            records[index] = .task(task)
        }
        var synced = SyncFile()
        _ = synced.store(records.map { .save($0) })
        try folder.syncFileOnDisk.save(synced)

        let tasks = try await folder.appWithSync().commands.execute(ListBoard(), as: .user).columns.flatMap(\.tasks)

        #expect(tasks.map(\.title) == ["New title"])
    }

    /// The engine forgets what waits for upload when the app is closed before it saved its state.
    @Test func importedRecordsAreQueuedAgainAtEveryLaunchUntilICloudHasThem() async throws {
        defer { folder.remove() }
        let old = folder.appWithoutSync()
        let first = TrackerRecord.task(try await old.execute(CreateTask(title: "First"), as: .user)).id
        let second = TrackerRecord.task(try await old.execute(CreateTask(title: "Second"), as: .user)).id
        _ = try folder.syncFileOnDisk.load()

        var file = try folder.syncFileOnDisk.load().file

        let queued = Set(file.changesToQueueAtLaunch.map { UploadBatch.recordID(of: $0) })
        #expect(queued.isSuperset(of: [first, second].map(CloudKitRecordMapper.recordID(for:))))
        // The default Statuses wait until it is known which ones iCloud has.
        #expect(queued.allSatisfy { CloudKitRecordMapper.trackerRecordID(for: $0)?.kind != .status })

        let uploaded = try CloudKitRecordMapper.makeCKRecord(for: #require(file.records[first]))
        _ = try file.receive(uploaded, hasPendingSave: true)
        let left = file.changesToQueueAtLaunch.map { UploadBatch.recordID(of: $0) }
        #expect(!left.contains(CloudKitRecordMapper.recordID(for: first)))
        #expect(left.contains(CloudKitRecordMapper.recordID(for: second)))
    }

    /// Lets the first complete fetch arrive and waits until the app shows it.
    private func fetch(_ records: [TrackerRecord], to store: EnginelessStore, of app: CommandLayer) async throws {
        let updates = await app.updates()
        try await store.fetch(records)
        guard !records.isEmpty else { return }
        for await _ in updates { break }
    }
}

/// A temporary data folder, as the app has one in Application Support.
struct SyncFolder {
    let url = FileManager.default.temporaryDirectory.appending(path: "organaiser-tests-\(UUID().uuidString)")
    var localFile: URL { url.appending(path: "Tracker.json") }
    var syncFileOnDisk: SyncFileOnDisk {
        SyncFileOnDisk(url: url.appending(path: "Tracker-CloudKit.json"), localFile: localFile)
    }

    func appWithoutSync(now: Date = Date(timeIntervalSince1970: 1_800_000_000)) -> CommandLayer {
        CommandLayer(store: FileTrackerStore(file: localFile), clock: FixedWallClock(now: now))
    }

    /// Starts the app with sync; call it again to restart.
    func appWithSync(
        now: Date = Date(timeIntervalSince1970: 1_800_000_000)
    ) -> (commands: CommandLayer, store: EnginelessStore) {
        let store = EnginelessStore(disk: syncFileOnDisk)
        return (CommandLayer(store: store, clock: FixedWallClock(now: now)), store)
    }

    func remove() { try? FileManager.default.removeItem(at: url) }
}

/// The CloudKit adapter's file and rules without the sync engine, which needs a signed app.
actor EnginelessStore: TrackerStore {
    private let disk: SyncFileOnDisk
    private var data: SyncFile?
    private(set) var importProblem: SyncProblem?
    private var subscriber: AsyncStream<RemoteChanges>.Continuation?

    init(disk: SyncFileOnDisk) { self.disk = disk }

    func load() throws -> [TrackerRecord] { Array(try file().records.values) }

    func apply(_ changes: [TrackerChange]) throws {
        var updated = try file()
        _ = updated.store(changes)
        try save(updated)
    }

    func remoteChanges() -> AsyncStream<RemoteChanges> {
        let (stream, continuation) = AsyncStream<RemoteChanges>.makeStream()
        subscriber = continuation
        return stream
    }

    /// The first complete fetch after the user signed in to iCloud brings these records.
    func fetch(_ records: [TrackerRecord]) throws {
        var updated = try file()
        var changes: [TrackerChange] = try records.map {
            let ckRecord = try CloudKitRecordMapper.makeCKRecord(for: $0)
            return .save(try updated.receive(ckRecord, hasPendingSave: true))
        }
        changes += updated.finishFetch().dropped.map { .delete($0) }
        try save(updated)
        subscriber?.yield(RemoteChanges(changes, isComplete: true))
    }

    /// The user signed out of iCloud: this device forgets the account's data.
    func signOut() throws {
        var updated = try file()
        updated.removeAccountData()
        try save(updated)
    }

    func file() throws -> SyncFile {
        if let data { return data }
        let loaded = try disk.load()
        importProblem = loaded.importProblem
        data = loaded.file
        return loaded.file
    }

    private func save(_ updated: SyncFile) throws {
        try disk.save(updated)
        data = updated
    }
}
