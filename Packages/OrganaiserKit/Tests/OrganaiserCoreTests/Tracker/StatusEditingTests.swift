import Foundation
import OrganaiserCore
import Testing

struct StatusEditingTests {
    static let backlog = Status.defaults[0].id
    static let toDo = Status.defaults[1].id
    static let inProgress = Status.defaults[2].id
    static let onHold = Status.defaults[3].id
    static let done = Status.defaults[4].id

    @Test func aNewStatusIsAddedBeforeDone() async throws {
        let commands = makeCommandLayer()

        let review = try await commands.execute(CreateStatus(name: " Review "), as: .user)

        #expect(review.name == "Review")
        let names = try await commands.execute(ListStatuses(), as: .user).map(\.name)
        #expect(names == ["Backlog", "To Do", "In Progress", "On Hold", "Review", "Done"])
    }

    @Test func aNewStatusCanGoToAChosenPlace() async throws {
        let commands = makeCommandLayer()

        _ = try await commands.execute(CreateStatus(name: "Ideas", position: 1), as: .user)

        let names = try await commands.execute(ListStatuses(), as: .user).map(\.name)
        #expect(names == ["Backlog", "Ideas", "To Do", "In Progress", "On Hold", "Done"])
    }

    @Test(arguments: [0, 5, -1])
    func aNewStatusCannotGoBeforeBacklogOrAfterDone(position: Int) async throws {
        let commands = makeCommandLayer()

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(CreateStatus(name: "Ideas", position: position), as: .user)
        }

        #expect(error?.field == "position")
    }

    @Test(arguments: ["", "  ", "to do"])
    func aStatusNeedsAUniqueName(name: String) async throws {
        let commands = makeCommandLayer()

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(CreateStatus(name: name), as: .user)
        }

        #expect(error?.field == "name")
        #expect(try await commands.execute(ListStatuses(), as: .user).count == 5)
    }

    @Test func addingAStatusIsLoggedWithItsActorAndCanBeUndone() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateStatus(name: "Review"), as: .agent(name: "Claude"))
        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(entry.commandName == "create_status")
        #expect(entry.actor == .agent(name: "Claude"))
        #expect(entry.summary == "Created Status “Review”")

        try await commands.execute(UndoChange(entryID: entry.id), as: .user)

        let statuses = try await commands.execute(ListStatuses(), as: .user)
        #expect(statuses == Status.defaults)
    }
}

extension CommandError {
    /// The argument a validation error names.
    var field: String? {
        guard case .validation(let field, _) = self else { return nil }
        return field
    }
}
