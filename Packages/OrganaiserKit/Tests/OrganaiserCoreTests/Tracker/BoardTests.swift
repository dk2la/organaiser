import OrganaiserCore
import Testing

struct BoardTests {
    @Test func aNewOrganizerHasTheDefaultStatusesInOrder() async throws {
        let commands = makeCommandLayer()

        let board = try await commands.execute(ListBoard(), as: .user)

        #expect(board.columns.map(\.name) == ["Backlog", "To Do", "In Progress", "Done", "Canceled"])
        #expect(board.columns.map(\.category) == [.backlog, .unstarted, .started, .completed, .canceled])
    }

    @Test func defaultStatusesAreCreatedOnlyOnce() async throws {
        let store = InMemoryTrackerStore()
        _ = try await makeCommandLayer(store: store).execute(ListBoard(), as: .user)

        let board = try await makeCommandLayer(store: store).execute(ListBoard(), as: .user)

        #expect(board.columns.count == 5)
    }
}
