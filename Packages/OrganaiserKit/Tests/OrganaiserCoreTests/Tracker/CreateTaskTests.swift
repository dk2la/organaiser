import OrganaiserCore
import Testing

struct CreateTaskTests {
    @Test func aTaskWithOnlyATitleLandsInBacklogWithKeyT1() async throws {
        let commands = makeCommandLayer()

        let task = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)

        #expect(task.key.description == "T-1")
        let board = try await commands.execute(ListBoard(), as: .user)
        #expect(board.columns.first?.status.name == "Backlog")
        #expect(board.columns.first?.tasks.map(\.title) == ["Buy milk"])
    }
}
