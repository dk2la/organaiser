import Foundation
import OrganaiserCore
import Testing

struct FileTrackerStoreTests {
    let file = FileManager.default.temporaryDirectory
        .appending(path: "organaiser-tests-\(UUID().uuidString)")
        .appending(path: "Tracker.json")

    @Test func tasksAndTheActivityLogSurviveAnAppRestart() async throws {
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let before = CommandLayer(store: FileTrackerStore(file: file), clock: FixedWallClock(now: .now))
        _ = try await before.execute(CreateTask(title: "Survives"), as: .user)

        let after = CommandLayer(store: FileTrackerStore(file: file), clock: FixedWallClock(now: .now))

        let tasks = try await after.execute(ListTasks(.board()), as: .user).groups.flatMap(\.tasks)
        #expect(tasks.map(\.title) == ["Survives"])
        #expect(try await after.execute(ListActivityLog(), as: .user).map(\.commandName) == ["create_task"])
        #expect(try await after.execute(CreateTask(title: "Next"), as: .user).key.description == "T-2")
    }

    @Test func anUnreadableFileIsAStorageError() async throws {
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: file)
        let commands = CommandLayer(store: FileTrackerStore(file: file), clock: FixedWallClock(now: .now))

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(ListTasks(.board()), as: .user)
        }

        guard case .storageFailed = error else {
            Issue.record("Expected a storage error, got \(String(describing: error))")
            return
        }
    }
}
