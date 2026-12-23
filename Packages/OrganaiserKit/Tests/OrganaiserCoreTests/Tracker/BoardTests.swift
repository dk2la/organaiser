import OrganaiserCore
import Testing

struct BoardTests {
    @Test func aNewOrganizerHasTheDefaultStatusesInOrder() async throws {
        let commands = makeCommandLayer()

        let board = try await commands.execute(ListTasks(.board()), as: .user)

        #expect(board.groups.map(\.name) == ["Backlog", "To Do", "In Progress", "Done", "Canceled"])
        #expect(board.groups.map(board.category(of:)) == [.backlog, .unstarted, .started, .completed, .canceled])
    }

    @Test func defaultStatusesAreCreatedOnlyOnce() async throws {
        let store = InMemoryTrackerStore()
        _ = try await makeCommandLayer(store: store).execute(ListTasks(.board()), as: .user)

        let board = try await makeCommandLayer(store: store).execute(ListTasks(.board()), as: .user)

        #expect(board.groups.count == 5)
    }
}
