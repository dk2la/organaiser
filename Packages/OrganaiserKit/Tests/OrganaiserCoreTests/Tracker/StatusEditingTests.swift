import Foundation
import OrganaiserCore
import Testing

struct StatusEditingTests {
    @Test func aNewStatusIsAddedAtTheEndOfItsCategory() async throws {
        let commands = makeCommandLayer()

        let review = try await commands.execute(CreateStatus(name: " Review ", category: .started), as: .user)
        _ = try await commands.execute(CreateStatus(name: "Ideas", category: .backlog), as: .user)

        #expect(review.name == "Review")
        #expect(review.category == .started)
        let names = try await commands.execute(ListStatuses(), as: .user).map(\.name)
        #expect(names == ["Backlog", "Ideas", "To Do", "In Progress", "Review", "Done", "Canceled"])
    }

    @Test func aNewStatusCanGoToAChosenPlaceInItsCategory() async throws {
        let commands = makeCommandLayer()

        _ = try await commands.execute(CreateStatus(name: "Design", category: .started, position: 0), as: .user)

        let names = try await commands.execute(ListStatuses(), as: .user).map(\.name)
        #expect(names == ["Backlog", "To Do", "Design", "In Progress", "Done", "Canceled"])
    }

    @Test(arguments: [2, -1])
    func aNewStatusStaysWithinItsCategory(position: Int) async throws {
        let commands = makeCommandLayer()

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(
                CreateStatus(name: "Ideas", category: .started, position: position), as: .user)
        }

        #expect(error?.field == "position")
    }

    @Test(arguments: ["", "  ", "to do"])
    func aStatusNeedsAUniqueName(name: String) async throws {
        let commands = makeCommandLayer()

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(CreateStatus(name: name, category: .started), as: .user)
        }

        #expect(error?.field == "name")
        #expect(try await commands.execute(ListStatuses(), as: .user).count == 5)
    }

    @Test func addingAStatusIsLoggedWithItsActorAndCanBeUndone() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateStatus(name: "Review", category: .started), as: .agent(name: "Claude"))
        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(entry.commandName == "create_status")
        #expect(entry.actor == .agent(name: "Claude"))
        #expect(entry.summary == "Created Status “Review”")

        try await commands.execute(UndoChange(entryID: entry.id), as: .user)

        let statuses = try await commands.execute(ListStatuses(), as: .user)
        #expect(statuses == Status.defaults)
    }

    @Test func theCreationOfAStatusThatNowHasTasksIsNotUndone() async throws {
        let commands = makeCommandLayer()
        let review = try await commands.execute(CreateStatus(name: "Review", category: .started), as: .user)
        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        _ = try await commands.execute(CreateTask(title: "Check it", statusID: review.id), as: .user)

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(UndoChange(entryID: entry.id), as: .user)
        }

        #expect(error?.localizedDescription.contains("T-1 would be in a Status that does not exist") == true)
    }
}

extension CommandError {
    /// The argument a validation error names.
    var field: String? {
        guard case .validation(let field, _) = self else { return nil }
        return field
    }
}
