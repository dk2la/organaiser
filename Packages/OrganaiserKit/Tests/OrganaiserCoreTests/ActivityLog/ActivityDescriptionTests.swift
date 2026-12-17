import Foundation
import OrganaiserCore
import Testing

struct ActivityDescriptionTests {
    private func latestSummary(_ commands: CommandLayer) async throws -> String? {
        try await commands.execute(ListActivityLog(), as: .user).first?.summary
    }

    @Test func creatingATaskReadsAsCreatedWithItsKeyAndTitle() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)

        #expect(try await latestSummary(commands) == "Created Task T-1 “Buy milk”")
    }

    @Test func changingATaskReadsAsChanged() async throws {
        let commands = makeCommandLayer()
        let task = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        try await commands.execute(RetitleTask(taskID: task.id, title: "Buy oat milk"), as: .user)

        #expect(try await latestSummary(commands) == "Changed Task T-1 “Buy oat milk”")
    }

    @Test func anUndoReadsAsUndoOfWhatItChanged() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        let creation = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        try await commands.execute(UndoChange(entryID: creation.id), as: .user)

        #expect(try await latestSummary(commands) == "Undo: removed Task T-1 “Buy milk”")
    }
}
