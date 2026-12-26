import Foundation
@testable import OrganaiserCore
import Testing

struct FileTrackerStoreTests {
    /// The file of the versions that kept everything in JSON. The database is beside it.
    private let file = FileManager.default.temporaryDirectory
        .appending(path: "organaiser-tests-\(UUID().uuidString)")
        .appending(path: "Tracker.json")
    private var databaseFile: URL { TrackerDatabase.file(besides: file) }

    private func app() -> CommandLayer {
        CommandLayer(store: FileTrackerStore(file: file), clock: FixedWallClock(now: .now))
    }

    private func titles(_ app: CommandLayer) async throws -> [String] {
        try await app.execute(ListTasks(.board()), as: .user).groups.flatMap(\.tasks).map(\.title)
    }

    private func remove() { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }

    private func makeFolder() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    @Test func tasksAndTheActivityLogSurviveAnAppRestart() async throws {
        defer { remove() }
        _ = try await app().execute(CreateTask(title: "Survives"), as: .user)

        let after = app()

        #expect(try await titles(after) == ["Survives"])
        #expect(try await after.execute(ListActivityLog(), as: .user).map(\.commandName) == ["create_task"])
        #expect(try await after.execute(CreateTask(title: "Next"), as: .user).key.description == "T-2")
    }

    @Test func aChangeFromBeforeTheRestartCanBeUndone() async throws {
        defer { remove() }
        let before = app()
        _ = try await before.execute(CreateTask(title: "First"), as: .user)
        _ = try await before.execute(EditTask(task: "T-1", title: "Second"), as: .user)

        let after = app()
        let log = try await after.execute(ListActivityLog(), as: .user)
        let entry = try #require(log.first { $0.commandName == EditTask.name })
        #expect(entry.changes.map(\.before?.task?.title) == ["First"])
        try await after.execute(UndoChange(entryID: entry.id), as: .user)

        #expect(try await titles(after) == ["First"])
        #expect(try await titles(app()) == ["First"])
    }

    @Test func whatWasDeletedIsGoneAfterARestart() async throws {
        defer { remove() }
        let before = app()
        _ = try await before.execute(CreateTask(title: "Old"), as: .user)
        _ = try await before.execute(DeleteTask(task: "T-1"), as: .user)
        _ = try await before.execute(EmptyTrash(), as: .user)

        #expect(try await FileTrackerStore(file: file).load().allSatisfy { $0.id.kind != .task })
    }

    @Test func aProvisionalRecordNeverReplacesAStoredOne() async throws {
        defer { remove() }
        let store = FileTrackerStore(file: file)
        var status = Status.defaults[0]
        status.name = "Mine"
        try await store.apply([.save(.status(status)), .saveProvisional(.status(Status.defaults[0]))])

        #expect(try await FileTrackerStore(file: file).load() == [.status(status)])
    }

    /// The point of the database: the rest of the data stays where it is.
    @Test func aChangeWritesAFewKilobytesHoweverMuchDataThereIs() async throws {
        defer { remove() }
        let store = FileTrackerStore(file: file)
        let notes = (0..<2_000).map { number in
            Note(id: UUID(), title: "Note \(number)", body: String(repeating: "word ", count: 200), createdAt: .now)
        }
        try await store.apply(notes.map { .save(.note($0)) })
        let log = URL(filePath: databaseFile.path(percentEncoded: false) + "-wal")
        let size = { try #require(try log.resourceValues(forKeys: [.fileSizeKey]).fileSize) }
        let before = try size()

        for var note in notes.prefix(3) {
            note.title = "Changed"
            try await store.apply([.save(.note(note))])
        }

        #expect(try size() - before < 100_000)
    }

    // MARK: Problems

    @Test func anUnreadableFileIsAStorageError() async throws {
        defer { remove() }
        try makeFolder()
        try Data("not json".utf8).write(to: file)

        await expectStorageError()

        #expect(try Data(contentsOf: file) == Data("not json".utf8))
    }

    @Test func aDamagedDatabaseIsAStorageErrorAndNotAnEmptyTracker() async throws {
        defer { remove() }
        try makeFolder()
        try Data(repeating: 7, count: 5_000).write(to: databaseFile)

        await expectStorageError()

        #expect(try Data(contentsOf: databaseFile) == Data(repeating: 7, count: 5_000))
    }

    @Test func aDatabaseOfANewerVersionIsLeftAlone() async throws {
        defer { remove() }
        _ = try await app().execute(CreateTask(title: "New"), as: .user)
        try SQLiteConnection(file: databaseFile).run("PRAGMA user_version = 99")

        await expectStorageError()
    }

    private func expectStorageError() async {
        let commands = app()
        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(ListTasks(.board()), as: .user)
        }
        guard case .storageFailed = error else {
            Issue.record("Expected a storage error, got \(String(describing: error))")
            return
        }
    }

    // MARK: The JSON file of earlier versions

    /// What an earlier version left: all records in one JSON file and no database.
    private func writeJSON(_ titles: String...) async throws {
        for title in titles { _ = try await app().execute(CreateTask(title: title), as: .user) }
        let records = try await FileTrackerStore(file: file).load()
        remove()
        try makeFolder()
        try JSONEncoder().encode(records).write(to: file)
    }

    @Test func theDataOfAnEarlierVersionIsThereAndItsFileStaysAsItWas() async throws {
        defer { remove() }
        try await writeJSON("Old")
        let before = try Data(contentsOf: file)

        let updated = app()
        #expect(try await titles(updated) == ["Old"])
        _ = try await updated.execute(EditTask(task: "T-1", title: "New"), as: .user)

        #expect(try await titles(app()) == ["New"])
        #expect(try Data(contentsOf: file) == before)
    }

    /// The app was closed after the database was made and before the data was in it.
    @Test func anImportThatWasInterruptedStartsOver() async throws {
        defer { remove() }
        try await writeJSON("Old")
        try SQLiteConnection(file: databaseFile).run("PRAGMA journal_mode = WAL")

        #expect(try FileTrackerStore.records(in: file)?.contains { $0.task?.title == "Old" } == true)
        #expect(try await titles(app()) == ["Old"])
    }
}
