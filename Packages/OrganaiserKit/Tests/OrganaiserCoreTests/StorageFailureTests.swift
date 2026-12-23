import OrganaiserCore
import Testing

struct StorageFailureTests {
    struct DiskFull: Error {}

    @Test func aFailedSaveIsAStorageErrorAndTheChangeIsNotKept() async throws {
        let store = InMemoryTrackerStore()
        let commands = makeCommandLayer(store: store)
        _ = try await commands.execute(ListTasks(.board()), as: .user)
        await store.failNextApply(with: DiskFull())

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(CreateTask(title: "Lost"), as: .user)
        }

        guard case .storageFailed = error else {
            Issue.record("Expected a storage error, got \(String(describing: error))")
            return
        }

        let board = try await commands.execute(ListTasks(.board()), as: .user)
        #expect(board.groups.allSatisfy { $0.tasks.isEmpty })
        #expect(try await commands.execute(ListActivityLog(), as: .user).isEmpty)
    }
}
