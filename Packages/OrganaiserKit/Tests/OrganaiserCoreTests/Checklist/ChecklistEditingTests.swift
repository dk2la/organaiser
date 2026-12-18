import Foundation
import OrganaiserCore
import Testing

struct ChecklistEditingTests {
    /// A layer with Task T-1 “Plan the trip” and the Checklist items `titles`; returns their ids in order.
    private func taskWithChecklist(
        _ titles: [String], in commands: CommandLayer
    ) async throws -> [ChecklistItem.ID] {
        _ = try await commands.execute(CreateTask(title: "Plan the trip"), as: .user)
        for title in titles {
            _ = try await commands.execute(AddChecklistItem(task: "T-1", title: title), as: .user)
        }
        return try await checklist(of: commands).map(\.id)
    }

    private func checklist(of commands: CommandLayer) async throws -> [ChecklistItem] {
        try await commands.execute(GetTask(task: "T-1"), as: .user).task.checklistItems
    }

    @Test func aChecklistItemIsTickedAndUnticked() async throws {
        let commands = makeCommandLayer()
        let ids = try await taskWithChecklist(["Book flights", "Book a hotel"], in: commands)

        _ = try await commands.execute(SetChecklistItemDone(task: "T-1", item: ids[1], isDone: true), as: .user)
        #expect(try await checklist(of: commands).map(\.isDone) == [false, true])

        _ = try await commands.execute(SetChecklistItemDone(task: "T-1", item: ids[1], isDone: false), as: .user)
        #expect(try await checklist(of: commands).map(\.isDone) == [false, false])
    }

    @Test func aChecklistItemIsEdited() async throws {
        let commands = makeCommandLayer()
        let ids = try await taskWithChecklist(["Book flights"], in: commands)

        _ = try await commands.execute(EditChecklistItem(task: "T-1", item: ids[0], title: " Book a train "), as: .user)

        #expect(try await checklist(of: commands).map(\.title) == ["Book a train"])
    }

    @Test func anEditedChecklistItemNeedsATitle() async throws {
        let commands = makeCommandLayer()
        let ids = try await taskWithChecklist(["Book flights"], in: commands)

        let error = await #expect(throws: CommandError.self) {
            _ = try await commands.execute(EditChecklistItem(task: "T-1", item: ids[0], title: ""), as: .user)
        }

        #expect(error == .validation(field: "title", message: "A Checklist item needs a title."))
    }

    @Test(arguments: [
        (0, 2, ["B", "C", "A"]),
        (2, 0, ["C", "A", "B"]),
        (1, 1, ["A", "B", "C"]),
        (0, 1, ["B", "A", "C"])
    ])
    func aChecklistItemIsMovedToAPosition(from: Int, position: Int, expected: [String]) async throws {
        let commands = makeCommandLayer()
        let ids = try await taskWithChecklist(["A", "B", "C"], in: commands)

        _ = try await commands.execute(MoveChecklistItem(task: "T-1", item: ids[from], position: position), as: .user)

        #expect(try await checklist(of: commands).map(\.title) == expected)
    }

    @Test(arguments: [-1, 3])
    func aPositionOutsideTheChecklistIsRejected(position: Int) async throws {
        let commands = makeCommandLayer()
        let ids = try await taskWithChecklist(["A", "B", "C"], in: commands)

        let error = await #expect(throws: CommandError.self) {
            _ = try await commands.execute(MoveChecklistItem(task: "T-1", item: ids[0], position: position), as: .user)
        }

        #expect(error == .validation(
            field: "position",
            message: "The position must be between 0 and 2 (0 is the top of the checklist)."
        ))
    }

    @Test func aChecklistItemIsRemoved() async throws {
        let commands = makeCommandLayer()
        let ids = try await taskWithChecklist(["A", "B", "C"], in: commands)

        _ = try await commands.execute(RemoveChecklistItem(task: "T-1", item: ids[1]), as: .user)

        #expect(try await checklist(of: commands).map(\.title) == ["A", "C"])
    }

    @Test func anUnknownChecklistItemIsReported() async throws {
        let commands = makeCommandLayer()
        _ = try await taskWithChecklist(["A"], in: commands)
        let unknown = UUID()

        let error = await #expect(throws: CommandError.self) {
            _ = try await commands.execute(RemoveChecklistItem(task: "T-1", item: unknown), as: .user)
        }

        #expect(error == .notFound("The Checklist item \(unknown.uuidString) of Task T-1"))
    }
}
