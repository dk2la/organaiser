import Foundation
import OrganaiserCore
import Testing

/// Moving several Tasks to Trash in one step.
struct DeleteTasksTests {
    private let commands = makeCommandLayer()

    private func shown() async throws -> [String] {
        try await commands.execute(ListTasks(ViewQuery()), as: .user).groups.flatMap(\.tasks).map(\.title)
    }

    @Test func severalTasksGoToTrashAsOneChangeThatIsUndoneTogether() async throws {
        for title in ["One", "Two", "Three"] { _ = try await commands.execute(CreateTask(title: title), as: .user) }
        let before = try await commands.execute(ListActivityLog(), as: .user).count
        let deleted = try await commands.execute(DeleteTasks(["T-1", "T-3"]), as: .user)
        #expect(deleted.map(\.title) == ["One", "Three"])
        #expect(try await shown() == ["Two"])
        #expect(try await commands.execute(ListActivityLog(), as: .user).count == before + 1)
        try await commands.execute(UndoLastChange(), as: .user)
        #expect(try await shown() == ["One", "Two", "Three"])
    }

    @Test(arguments: [["T-1", "T-2"], ["T-2", "T-1"]])
    func aSubtaskSelectedWithItsParentStaysTogetherWithIt(_ keys: [String]) async throws {
        _ = try await commands.execute(CreateTask(title: "Parent"), as: .user)
        _ = try await commands.execute(
            CreateTasks([NewTask(title: "Child", fields: TaskFields(parent: "T-1"))]), as: .user)
        _ = try await commands.execute(DeleteTasks(keys), as: .user)
        #expect(try await shown().isEmpty)
        let parent = try #require(try await commands.execute(ListTrash(), as: .user).first { $0.title == "Parent" })
        _ = try await commands.execute(RestoreFromTrash(item: parent.id), as: .user)
        #expect(try await shown() == ["Parent", "Child"])
    }

    @Test func anUnknownTaskIsNamedAndNothingIsDeleted() async throws {
        _ = try await commands.execute(CreateTask(title: "One"), as: .user)
        await #expect(throws: CommandError.self) { try await commands.execute(DeleteTasks(["T-1", "T-9"]), as: .user) }
        await #expect(throws: CommandError.self) { try await commands.execute(DeleteTasks([]), as: .user) }
        #expect(try await shown() == ["One"])
    }
}
