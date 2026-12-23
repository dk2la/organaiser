import CloudKit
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
        let toDo = Status.defaults[1], inProgress = Status.defaults[2]
        _ = try await old.execute(RenameStatus(statusID: toDo.id, name: "Mac To Do"), as: .user)
        let review = try await old.execute(CreateStatus(name: "Review", category: .started), as: .user)
        _ = try await old.execute(CreateTask(title: "Waiting", statusID: inProgress.id), as: .user)
        _ = try await old.execute(CreateTask(title: "Reviewed", statusID: review.id), as: .user)
        let iPhone = CommandLayer(store: InMemoryTrackerStore(), clock: FixedWallClock(now: start))
        _ = try await iPhone.execute(RenameStatus(statusID: toDo.id, name: "Next"), as: .user)
        _ = try await iPhone.execute(CreateStatus(name: "Doing", category: .started), as: .user)
        _ = try await iPhone.execute(DeleteStatus(statusID: inProgress.id), as: .user)
        let (mac, store) = folder.appWithSync()
        _ = try await mac.execute(ListBoard(), as: .user)

        try await fetch(try await iPhone.execute(ListStatuses(), as: .user).map { .status($0) }, to: store, of: mac)

        // In Progress was replaced on the iPhone: its Task moves to Backlog.
        #expect(try await tasksByStatus(in: mac) == [
            "Backlog": ["Waiting"], "Next": [], "Doing": [], "Review": ["Reviewed"], "Done": [], "Canceled": []
        ])
    }

    @Test func importedStatusesKeepTheirNamesWhenICloudIsEmpty() async throws {
        defer { folder.remove() }
        let old = folder.appWithoutSync()
        _ = try await old.execute(RenameStatus(statusID: Status.defaults[1].id, name: "Next"), as: .user)
        let (mac, store) = folder.appWithSync()
        let before = try await mac.execute(ListStatuses(), as: .user)

        try await fetch([], to: store, of: mac)

        #expect(before.map(\.name) == ["Backlog", "Next", "In Progress", "Done", "Canceled"])
        #expect(try await mac.execute(ListStatuses(), as: .user) == before)
    }

    /// The local file is from before Status categories; the iPhone was updated earlier and changed its Statuses.
    @Test func aFileFromBeforeStatusCategoriesMeetsMigratedDataInICloud() async throws {
        defer { folder.remove() }
        let review = UUID()
        try writeFileFromBeforeStatusCategories(review: review)
        let iPhoneStore = InMemoryTrackerStore(
            records: try #require(try FileTrackerStore.records(in: folder.localFile))
                .filter { $0.id.kind == .status && $0.id.name != review.uuidString })
        let iPhone = CommandLayer(store: iPhoneStore, clock: FixedWallClock(now: start))
        _ = try await iPhone.execute(RenameStatus(statusID: Status.defaults[1].id, name: "Next"), as: .user)
        _ = try await iPhone.execute(DeleteStatus(statusID: Self.onHold), as: .user)
        _ = try await iPhone.execute(CreateStatus(name: "Dropped", category: .canceled), as: .user)
        _ = try await iPhone.execute(DeleteStatus(statusID: Status.defaults[4].id), as: .user)
        let iCloud = try await iPhoneStore.load()
        let (mac, store) = folder.appWithSync()
        #expect(try await tasksByStatus(in: mac) == [
            "Backlog": [], "To Do": [], "In Progress": [], "On Hold": ["Paused"], "Review": ["Reviewed"],
            "Done": ["Finished"], "Canceled": []
        ])

        try await fetch(iCloud, to: store, of: mac)

        let expected = [
            "Backlog": ["Paused"], "Next": [], "In Progress": [], "Review": ["Reviewed"], "Done": ["Finished"],
            "Dropped": []
        ]
        #expect(try await tasksByStatus(in: mac) == expected)
        #expect(try await tasksByStatus(in: folder.appWithSync().commands) == expected)
        let uploads = try await store.recordsToUpload().map(\.id).filter { $0.kind == .status }
        #expect(uploads == [TrackerRecordID(kind: .status, name: review.uuidString)])
    }

    @Test func aFileFromBeforeStatusCategoriesIsUploadedToAnEmptyICloud() async throws {
        defer { folder.remove() }
        try writeFileFromBeforeStatusCategories(review: UUID())
        let (mac, store) = folder.appWithSync()
        let before = try await tasksByStatus(in: mac)

        try await fetch([], to: store, of: mac)

        #expect(try await tasksByStatus(in: mac) == before)
        #expect(Set(try await store.recordsToUpload()) == Set(try await store.load()))
    }

    private static let onHold = fixedID(4)

    private static func fixedID(_ number: Int) -> UUID {
        // swiftlint:disable:next force_unwrapping
        UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", number))!
    }

    /// The five default Statuses of that version and `review`, with a role instead of a category (written as
    /// JSON, because this version cannot write it any more), and a Task in On Hold, in Done and in `review`.
    private func writeFileFromBeforeStatusCategories(review: UUID) throws {
        let statuses = [
            (Self.fixedID(1), "Backlog", #","role":"backlog""#), (Self.fixedID(2), "To Do", ""),
            (Self.fixedID(3), "In Progress", ""), (Self.onHold, "On Hold", ""), (review, "Review", ""),
            (Self.fixedID(5), "Done", #","role":"done""#)
        ].enumerated().map { position, status in
            #"{"status":{"_0":{"id":"\#(status.0)","name":"\#(status.1)","position":\#(position)\#(status.2)}}}"#
        }
        let tasks = [
            Task(id: UUID(), key: TaskKey(prefix: "T", number: 1), title: "Paused", statusID: Self.onHold,
                 createdAt: start),
            Task(id: UUID(), key: TaskKey(prefix: "T", number: 2), title: "Reviewed", statusID: review,
                 createdAt: start),
            Task(id: UUID(), key: TaskKey(prefix: "T", number: 3), title: "Finished", statusID: Self.fixedID(5),
                 createdAt: start, doneAt: start)
        ].map { TrackerRecord.task($0) }
        let taskJSON = try tasks.map { String(bytes: try JSONEncoder().encode($0), encoding: .utf8) ?? "" }
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        try Data("[\((statuses + taskJSON).joined(separator: ","))]".utf8).write(to: folder.localFile)
    }

    private func tasksByStatus(in app: CommandLayer) async throws -> [String: [String]] {
        let columns = try await app.execute(ListBoard(), as: .user).columns
        return Dictionary(uniqueKeysWithValues: columns.map { ($0.status.name, $0.tasks.map(\.title)) })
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

    /// iCloud is empty, or an iPhone with its own Statuses, Tasks and Projects is already in use.
    @Test(arguments: [false, true], [false, true])
    func everythingImportedIsKeptAndUploadedAfterTheFirstFetch(
        iPhoneIsInUse: Bool, restartsBeforeUploading: Bool
    ) async throws {
        defer { folder.remove() }
        let old = folder.appWithoutSync()
        let review = try await old.execute(CreateStatus(name: "Review", category: .started), as: .user)
        let project = try await old.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        let task = try await old.execute(
            CreateTask(title: "Mac", projectKey: "WORK", statusID: review.id), as: .user)
        let note = try await old.execute(CreateNote(title: "Note"), as: .user)
        let capture = try await old.execute(QueueCapture(capture: UUID()), as: .user)
        let log = try await old.execute(ListActivityLog(), as: .user)
        let imported: [TrackerRecord] = [
            .status(review), .project(project), .task(task), .note(note), .capture(capture)
        ] + log.map { .activityEntry($0) }
        var (mac, store) = folder.appWithSync()
        _ = try await mac.execute(ListBoard(), as: .user)

        try await fetch(iPhoneIsInUse ? try await recordsOfAnIPhoneInUse() : [], to: store, of: mac)
        if restartsBeforeUploading { (mac, store) = folder.appWithSync() }

        let kept = try await store.load()
        #expect(Set(kept).isSuperset(of: imported))
        #expect(Set(try await store.recordsToUpload()).isSuperset(of: imported))
        let columns = try await mac.execute(ListBoard(), as: .user).columns
        #expect(columns.first { $0.status == review }?.tasks == [task])
    }

    /// E.g. a second Mac that was set up from the first, or a lost sync file.
    @Test(arguments: [false, true])
    func aNewerCopyInICloudWinsOverAnImportedOne(restartsBeforeTheFetch: Bool) async throws {
        defer { folder.remove() }
        let old = folder.appWithoutSync()
        _ = try await old.execute(CreateProject(name: "Old", key: "WORK"), as: .user)
        _ = try await old.execute(CreateTask(title: "Old 1"), as: .user)
        _ = try await old.execute(CreateTask(title: "Old 2"), as: .user)
        let iCloud = InMemoryTrackerStore(records: try #require(try FileTrackerStore.records(in: folder.localFile)))
        let iPhone = CommandLayer(store: iCloud, clock: FixedWallClock(now: start))
        _ = try await iPhone.execute(EditTask(task: "T-1", title: "New 1"), as: .user)
        _ = try await iPhone.execute(EditTask(task: "T-2", title: "New 2"), as: .user)
        _ = try await iPhone.execute(RenameProject(projectKey: "WORK", name: "New"), as: .user)
        _ = try await iPhone.execute(CreateTask(title: "New 3"), as: .user)
        var (mac, store) = folder.appWithSync()
        _ = try await mac.execute(ListBoard(), as: .user)
        if restartsBeforeTheFetch {
            (mac, store) = folder.appWithSync()
            _ = try await mac.execute(ListBoard(), as: .user)
        }

        let records = try await iCloud.load().sorted { $0.id.name < $1.id.name }
        for batch in [records.prefix(records.count / 2), records.suffix(from: records.count / 2)] {
            #expect(try await store.recordsToUpload().isEmpty)
            try await fetch(Array(batch), isComplete: false, to: store, of: mac)
        }
        try await store.fetch([])

        let tasks = try await mac.execute(ListBoard(), as: .user).columns.flatMap(\.tasks)
        #expect(Set(tasks.map(\.title)) == ["New 1", "New 2", "New 3"])
        #expect(try await mac.execute(ListProjects(), as: .user).map(\.name) == ["New"])
        // Anything still queued has iCloud's own value.
        #expect(Set(records).isSuperset(of: try await store.recordsToUpload()))
        let next = try await mac.execute(CreateTask(title: "Next"), as: .user)
        #expect(next.key.description == "T-4")
        #expect(try await store.recordsToUpload().contains(.task(next)))
    }

    @Test(arguments: [false, true])
    func changesToImportedTasksBeforeTheFirstFetchAreKept(iPhoneIsInUse: Bool) async throws {
        defer { folder.remove() }
        let old = folder.appWithoutSync()
        _ = try await old.execute(CreateTask(title: "Old 1"), as: .user)
        let deleted = try await old.execute(CreateTask(title: "Old 2"), as: .user)
        var (mac, store) = folder.appWithSync()
        let edited = try await mac.execute(EditTask(task: "T-1", title: "Edited"), as: .user)
        _ = try await mac.execute(DeleteTask(task: "T-2"), as: .user)
        _ = try await mac.execute(EmptyTrash(), as: .user)
        (mac, store) = folder.appWithSync()
        _ = try await mac.execute(ListBoard(), as: .user)

        try await fetch(iPhoneIsInUse ? try await recordsOfAnIPhoneInUse() : [], to: store, of: mac)

        #expect(try await store.load().contains(.task(edited)))
        let uploads = try await store.recordsToUpload()
        #expect(uploads.contains(.task(edited)))
        #expect(!uploads.map(\.id).contains(TrackerRecord.task(deleted).id))
        #expect(!(try await store.load()).map(\.id).contains(TrackerRecord.task(deleted).id))
    }

    /// iCloud has a copy written by a newer version of the app.
    @Test func anImportedRecordIsNotSentOverACopyThisVersionCannotRead() async throws {
        defer { folder.remove() }
        let toDo = Status.defaults[1]
        let review = try await folder.appWithoutSync().execute(CreateStatus(name: "Review", category: .started), as: .user)
        var file = try folder.syncFileOnDisk.load().file
        for status in [toDo, review] {
            let unreadable = try CloudKitRecordMapper.makeCKRecord(for: .status(status))
            unreadable["position"] = "written by a newer version" as NSString
            #expect(throws: (any Error).self) { try file.receive(unreadable, hasPendingSave: false) }
        }

        let settled = file.finishFetch()

        let queued = (settled.pending + file.changesToQueueAtLaunch).map { UploadBatch.recordID(of: $0) }
        for status in [toDo, review] {
            #expect(!queued.contains(CloudKitRecordMapper.recordID(for: TrackerRecord.status(status).id)))
        }
    }

    /// Everything in iCloud when an iPhone has been used with it: renamed, new and deleted Statuses, a
    /// Project and Tasks. Made later than what the Mac imports, so the imported records keep their keys.
    private func recordsOfAnIPhoneInUse() async throws -> [TrackerRecord] {
        let store = InMemoryTrackerStore()
        let iPhone = CommandLayer(store: store, clock: FixedWallClock(now: start.addingTimeInterval(60)))
        _ = try await iPhone.execute(RenameStatus(statusID: Status.defaults[1].id, name: "Next"), as: .user)
        let own = try await iPhone.execute(CreateStatus(name: "Waiting", category: .started), as: .user)
        _ = try await iPhone.execute(DeleteStatus(statusID: Status.defaults[2].id), as: .user)
        _ = try await iPhone.execute(CreateProject(name: "Home", key: "HOME"), as: .user)
        _ = try await iPhone.execute(CreateTask(title: "iPhone", projectKey: "HOME", statusID: own.id), as: .user)
        _ = try await iPhone.execute(CreateTask(title: "iPhone 2"), as: .user)
        return try await store.load()
    }

    /// Lets a fetch arrive and waits until the app shows it.
    private func fetch(
        _ records: [TrackerRecord], isComplete: Bool = true, to store: EnginelessStore, of app: CommandLayer
    ) async throws {
        let updates = await app.updates()
        try await store.fetch(records, isComplete: isComplete)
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
    /// The engine's queue. A restart loses it, as when the app is closed before the engine saved its state.
    private var pending: Set<CKRecord.ID> = []
    private(set) var importProblem: SyncProblem?
    private var subscriber: AsyncStream<RemoteChanges>.Continuation?

    init(disk: SyncFileOnDisk) { self.disk = disk }

    func load() throws -> [TrackerRecord] { Array(try file().records.values) }

    func apply(_ changes: [TrackerChange]) throws {
        var updated = try file()
        queue(updated.store(changes))
        try save(updated)
    }

    /// What the next upload would send.
    func recordsToUpload() throws -> [TrackerRecord] {
        let current = try file()
        return current.provisional.awaitsFetch ? [] : pending.compactMap(current.record(for:))
    }

    private func queue(_ changes: [CKSyncEngine.PendingRecordZoneChange]) {
        pending.formUnion(changes.map(UploadBatch.recordID(of:)))
    }

    func remoteChanges() -> AsyncStream<RemoteChanges> {
        let (stream, continuation) = AsyncStream<RemoteChanges>.makeStream()
        subscriber = continuation
        return stream
    }

    /// A fetch from iCloud brings these records; more batches follow unless it is complete.
    func fetch(_ records: [TrackerRecord], isComplete: Bool = true) throws {
        var updated = try file()
        var changes: [TrackerChange] = try records.map {
            let ckRecord = try CloudKitRecordMapper.makeCKRecord(for: $0)
            return .save(try updated.receive(ckRecord, hasPendingSave: pending.contains(ckRecord.recordID)))
        }
        if isComplete {
            let settled = updated.finishFetch()
            queue(settled.pending)
            changes += settled.dropped.map { .delete($0) }
        }
        try save(updated)
        subscriber?.yield(RemoteChanges(changes, isComplete: isComplete))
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
        queue(loaded.file.changesToQueueAtLaunch)
        return loaded.file
    }

    private func save(_ updated: SyncFile) throws {
        try disk.save(updated)
        data = updated
    }
}
