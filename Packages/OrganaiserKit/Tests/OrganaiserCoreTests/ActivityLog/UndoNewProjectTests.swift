import Foundation
import OrganaiserCore
import Testing

/// Undoing `create_project` leaves nothing of the Project behind, and does not take along what was added to it since.
struct UndoNewProjectTests {
    private let store = InMemoryTrackerStore()
    private let commands: CommandLayer

    init() {
        commands = makeCommandLayer(store: store)
    }

    /// Creates the Project WORK and returns the Activity log entry.
    private func createProject() async throws -> ActivityEntry {
        _ = try await commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        return try await commands.lastEntry()
    }

    private func expectRefusal(of entry: ActivityEntry, because reason: String) async throws {
        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(UndoChange(entryID: entry.id), as: .user)
        }
        #expect(error == .cannotUndo("This change can no longer be undone: \(reason)"))
        #expect(try await commands.execute(ListProjects(), as: .user).map(\.key) == ["WORK"])
    }

    @Test func aStatusAddedSinceRefusesTheUndo() async throws {
        let entry = try await createProject()
        let review = try await commands.execute(
            CreateStatus(name: "Review", category: .started, projectKey: "WORK"), as: .user)

        try await expectRefusal(of: entry, because: "the Project has Statuses added since, such as “Review”.")

        try await commands.execute(DeleteStatus(statusID: review.id), as: .user)
        try await commands.execute(UndoChange(entryID: entry.id), as: .user)
        #expect(try await commands.execute(ListProjects(), as: .user).isEmpty)
    }

    @Test func aConnectedRepositoryRefusesTheUndo() async throws {
        let entry = try await createProject()
        _ = try await commands.execute(ConnectRepository(projectKey: "WORK", repository: "dk2la/example"), as: .user)

        try await expectRefusal(of: entry, because: "the Project is connected to the repository dk2la/example.")
    }

    @Test func aStatusRuleRefusesTheUndo() async throws {
        let entry = try await createProject()
        _ = try await commands.execute(
            SetStatusRule(projectKey: "WORK", event: .merged, branch: "main", noAction: true), as: .user)

        try await expectRefusal(
            of: entry, because: "the Project has the Status rule for pull requests merged into “main”.")
    }

    @Test func otherwiseNothingIsLeftBehind() async throws {
        _ = try await commands.execute(ListTasks(.board()), as: .user)
        let before = Set(try await store.load().map(\.id))
        let entry = try await createProject()

        try await commands.execute(UndoChange(entryID: entry.id), as: .user)

        #expect(Set(try await store.load().map(\.id).filter { $0.kind != .activityEntry }) == before)
    }
}
