import Foundation
import OrganaiserCore
import Testing

/// Names of Statuses stay unique within their set when an Activity log entry is undone.
struct UndoStatusNameTests {
    private let commands = makeCommandLayer()

    @Test func aDeletedStatusWhoseNameIsTakenComesBackUnderAFreeOne() async throws {
        let review = try await create("Review")
        _ = try await commands.execute(CreateTask(title: "Check it", statusID: review.id), as: .user)
        let deletion = try await entry { try await delete(review) }
        _ = try await create("review")
        _ = try await create("Review 2")

        try await undo(deletion)

        #expect(try await names() == ["In Progress", "Review 3", "review", "Review 2"])
        let details = try await commands.execute(GetTask(task: "T-1"), as: .user)
        #expect(details.status.id == review.id)
        #expect(details.status.name == "Review 3")
    }

    @Test func theUndoCanBeUndoneAndRepeated() async throws {
        let review = try await create("Review")
        let deletion = try await entry { try await delete(review) }
        _ = try await create("Review")

        let undoing = try await entry { try await undo(deletion) }
        try await undo(undoing)
        #expect(try await names() == ["In Progress", "Review"])
        try await undo(deletion)
        #expect(try await names() == ["In Progress", "Review", "Review 2"])
    }

    @Test func aStatusOfAnotherSetDoesNotTakeTheName() async throws {
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        let review = try await create("Review")
        let deletion = try await entry { try await delete(review) }
        _ = try await commands.execute(
            CreateStatus(name: "Review", category: .started, projectKey: "ORG"), as: .user)

        try await undo(deletion)

        #expect(try await names() == ["In Progress", "Review"])
    }

    @Test func aRenameIsNotUndoneWhenTheOldNameIsTaken() async throws {
        let review = try await create("Review")
        let renaming = try await entry {
            _ = try await commands.execute(RenameStatus(statusID: review.id, name: "Testing"), as: .user)
        }
        _ = try await create("review")

        let error = await #expect(throws: CommandError.self) { try await undo(renaming) }

        #expect(error == .cannotUndo(
            "This change can no longer be undone: there is already a Status named “review” in this set."))
        #expect(try await names() == ["In Progress", "Testing", "review"])
    }

    // MARK: Helpers

    private func create(_ name: String) async throws -> Status {
        try await commands.execute(CreateStatus(name: name, category: .started), as: .user)
    }

    private func delete(_ status: Status) async throws {
        _ = try await commands.execute(DeleteStatus(statusID: status.id), as: .user)
    }

    private func undo(_ entry: ActivityEntry.ID) async throws {
        _ = try await commands.execute(UndoChange(entryID: entry), as: .user)
    }

    /// The Activity log entry of what `body` does.
    private func entry(_ body: () async throws -> Void) async throws -> ActivityEntry.ID {
        try await body()
        return try #require(try await commands.execute(ListActivityLog(), as: .user).first).id
    }

    /// The names of the Started Statuses, in order.
    private func names() async throws -> [String] {
        try await commands.execute(ListStatuses(), as: .user).filter { $0.category == .started }.map(\.name)
    }
}
