import Foundation
import OrganaiserCore
import Testing

/// Changing a Project key re-keys the Project's Tasks; their old keys stay valid as aliases.
struct ChangeProjectKeyTests {
    private func setUp() async throws -> CommandLayer {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        for title in ["One", "Two", "Three"] {
            _ = try await commands.execute(CreateTask(title: title, projectKey: "ORG"), as: .user)
        }
        return commands
    }

    @Test func changingTheKeyReKeysTheTasksAndKeepsTheOldKeysAsAliases() async throws {
        let commands = try await setUp()

        let project = try await commands.execute(ChangeProjectKey(projectKey: "org", newKey: "ogr"), as: .user)

        #expect(project.key == "OGR")
        let details = try await commands.execute(GetProject(projectKey: "OGR"), as: .user)
        #expect(details.tasks.map(\.key.description) == ["OGR-1", "OGR-2", "OGR-3"])
        #expect(try await commands.execute(GetTask(task: "ORG-2"), as: .user).task.key.description == "OGR-2")
        await #expect(throws: CommandError.notFound("Project ORG")) {
            try await commands.execute(GetProject(projectKey: "ORG"), as: .user)
        }
    }

    @Test func newTasksCountOnFromTheOldNumbers() async throws {
        let commands = try await setUp()
        _ = try await commands.execute(ChangeProjectKey(projectKey: "ORG", newKey: "OGR"), as: .user)

        let next = try await commands.execute(CreateTask(title: "Four", projectKey: "OGR"), as: .user)

        #expect(next.key.description == "OGR-4")
    }

    @Test func aKeyThatWasUsedBeforeHandsOutFreshNumbersSoNoAliasIsTakenTwice() async throws {
        let commands = try await setUp()
        // OGR-1 was handed out once and lives on as an alias of a Task that moved to WORK.
        _ = try await commands.execute(CreateProject(name: "Old", key: "OGR"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Old one", projectKey: "OGR"), as: .user)
        _ = try await commands.execute(MoveTaskToProject(task: "OGR-1", projectKey: "WORK"), as: .user)
        _ = try await commands.execute(ChangeProjectKey(projectKey: "OGR", newKey: "OLD"), as: .user)

        _ = try await commands.execute(ChangeProjectKey(projectKey: "ORG", newKey: "OGR"), as: .user)

        let details = try await commands.execute(GetProject(projectKey: "OGR"), as: .user)
        #expect(details.tasks.map(\.key.description) == ["OGR-2", "OGR-3", "OGR-4"])
        #expect(try await commands.execute(GetTask(task: "OGR-1"), as: .user).task.title == "Old one")
        #expect(try await commands.execute(GetTask(task: "ORG-1"), as: .user).task.key.description == "OGR-2")
    }

    @Test func theNewKeyMustBeValidAndFree() async throws {
        let commands = try await setUp()

        await #expect(throws: CommandError.projectKeyInUse("WORK")) {
            try await commands.execute(ChangeProjectKey(projectKey: "ORG", newKey: "work"), as: .user)
        }
        await #expect(throws: CommandError.self) {
            try await commands.execute(ChangeProjectKey(projectKey: "ORG", newKey: "O1"), as: .user)
        }
        await #expect(throws: CommandError.notFound("Project XYZ")) {
            try await commands.execute(ChangeProjectKey(projectKey: "XYZ", newKey: "ABC"), as: .user)
        }
    }

    @Test func keepingTheSameKeyChangesNothing() async throws {
        let commands = try await setUp()
        let before = try await commands.execute(ListActivityLog(), as: .user).count

        _ = try await commands.execute(ChangeProjectKey(projectKey: "ORG", newKey: "org"), as: .user)

        #expect(try await commands.execute(ListActivityLog(), as: .user).count == before)
    }

    @Test func aKeyChangeIsLoggedWithItsActorAndCanBeUndone() async throws {
        let commands = try await setUp()
        _ = try await commands.execute(ChangeProjectKey(projectKey: "ORG", newKey: "OGR"), as: .agent(name: "Claude"))
        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(entry.commandName == "change_project_key")
        #expect(entry.actor == .agent(name: "Claude"))
        #expect(entry.summary.hasPrefix("Changed the key of Project ORG “Organaiser” to OGR, "))

        try await commands.execute(UndoChange(entryID: entry.id), as: .user)

        let details = try await commands.execute(GetProject(projectKey: "ORG"), as: .user)
        #expect(details.tasks.map(\.key.description) == ["ORG-1", "ORG-2", "ORG-3"])
        #expect(details.tasks.allSatisfy { $0.aliases == nil })
    }

    @Test func undoingAKeyChangeIsRefusedOnceTheProjectHasANewTask() async throws {
        let commands = try await setUp()
        _ = try await commands.execute(ChangeProjectKey(projectKey: "ORG", newKey: "OGR"), as: .user)
        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        _ = try await commands.execute(CreateTask(title: "Four", projectKey: "OGR"), as: .user)

        await #expect(throws: CommandError.cannotUndo(
            "This change can no longer be undone: Task OGR-4 no longer matches its Project key."
        )) {
            try await commands.execute(UndoChange(entryID: entry.id), as: .user)
        }
    }
}
