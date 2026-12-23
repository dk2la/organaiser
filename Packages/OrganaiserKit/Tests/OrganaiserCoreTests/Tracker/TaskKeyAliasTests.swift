import Foundation
import OrganaiserCore
import Testing

/// Moving Tasks between Projects re-keys them; old Task keys stay valid as aliases.
struct TaskKeyAliasTests {
    private func setUp() async throws -> CommandLayer {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        for title in ["One", "Two", "Three"] {
            _ = try await commands.execute(CreateTask(title: title, projectKey: "ORG"), as: .user)
        }
        return commands
    }

    @Test func movingATaskToAnotherProjectGivesItANewKeyAndKeepsTheOldOneAsAnAlias() async throws {
        let commands = try await setUp()

        let moved = try await commands.execute(MoveTaskToProject(task: "ORG-3", projectKey: "WORK"), as: .user)

        #expect(moved.key.description == "WORK-1")
        #expect(moved.aliases?.map(\.description) == ["ORG-3"])
        let work = try await commands.execute(GetProject(projectKey: "WORK"), as: .user)
        #expect(work.tasks.map(\.key.description) == ["WORK-1"])
        let org = try await commands.execute(GetProject(projectKey: "ORG"), as: .user)
        #expect(org.tasks.map(\.key.description) == ["ORG-1", "ORG-2"])
    }

    @Test func theOldKeyStillFindsTheMovedTask() async throws {
        let commands = try await setUp()
        _ = try await commands.execute(MoveTaskToProject(task: "ORG-3", projectKey: "WORK"), as: .user)
        let board = try await commands.execute(ListTasks(.board(.project("WORK"))), as: .user)
        let done = try #require(board.groups.last.flatMap(board.status(of:)))

        let moved = try await commands.execute(MoveTask(task: "org-3", statusID: done.id), as: .user)

        #expect(moved.key.description == "WORK-1")
        #expect(moved.statusID == done.id)
    }

    @Test func movingBackGivesAFreshNumberAndKeepsEveryEarlierKey() async throws {
        let commands = try await setUp()
        _ = try await commands.execute(MoveTaskToProject(task: "ORG-3", projectKey: "WORK"), as: .user)

        let back = try await commands.execute(MoveTaskToProject(task: "WORK-1", projectKey: "ORG"), as: .user)
        let next = try await commands.execute(CreateTask(title: "Four", projectKey: "ORG"), as: .user)

        #expect(back.key.description == "ORG-4")
        #expect(back.aliases?.map(\.description) == ["ORG-3", "WORK-1"])
        #expect(next.key.description == "ORG-5")
    }

    @Test func takingATaskOutOfItsProjectGivesItATKey() async throws {
        let commands = try await setUp()

        let loose = try await commands.execute(MoveTaskToProject(task: "ORG-1", projectKey: nil), as: .user)

        #expect(loose.key.description == "T-1")
        #expect(loose.projectID == nil)
        let untriaged = try await commands.execute(ListTasks(.board(.project(nil))), as: .user)
        #expect(untriaged.groups.flatMap(\.tasks).map(\.key.description) == ["T-1"])
    }

    @Test func aTaskTakesItsKeyFromItsNewProjectEvenWhenUntriagedFirst() async throws {
        let commands = try await setUp()
        let loose = try await commands.execute(CreateTask(title: "Loose"), as: .user)

        let move = MoveTaskToProject(task: loose.key.description, projectKey: "work")
        let triaged = try await commands.execute(move, as: .user)

        #expect(triaged.key.description == "WORK-1")
        #expect(triaged.aliases?.map(\.description) == ["T-1"])
    }

    @Test func movingToTheProjectItIsAlreadyInChangesNothing() async throws {
        let commands = try await setUp()
        let before = try await commands.execute(ListActivityLog(), as: .user).count

        let same = try await commands.execute(MoveTaskToProject(task: "ORG-2", projectKey: "org"), as: .user)

        #expect(same.key.description == "ORG-2")
        #expect(same.aliases == nil)
        #expect(try await commands.execute(ListActivityLog(), as: .user).count == before)
    }

    @Test func movingToAnUnknownProjectIsNotFound() async throws {
        let commands = try await setUp()

        await #expect(throws: CommandError.notFound("Project XYZ")) {
            try await commands.execute(MoveTaskToProject(task: "ORG-1", projectKey: "XYZ"), as: .user)
        }
        await #expect(throws: CommandError.notFound("The Task “ORG-9”")) {
            try await commands.execute(MoveTaskToProject(task: "ORG-9", projectKey: "WORK"), as: .user)
        }
    }

    @Test func aMoveIsLoggedWithItsActorAndCanBeUndone() async throws {
        let commands = try await setUp()
        _ = try await commands.execute(MoveTaskToProject(task: "ORG-3", projectKey: "WORK"), as: .agent(name: "Claude"))
        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(entry.commandName == "move_task_to_project")
        #expect(entry.actor == .agent(name: "Claude"))
        #expect(entry.summary == "Moved Task ORG-3 “Three” to Project WORK as WORK-1")

        try await commands.execute(UndoChange(entryID: entry.id), as: .user)

        let org = try await commands.execute(GetProject(projectKey: "ORG"), as: .user)
        #expect(org.tasks.map(\.key.description) == ["ORG-1", "ORG-2", "ORG-3"])
        #expect(org.tasks.last?.aliases == nil)
        // Numbers are never reused, also after an undone move.
        let next = try await commands.execute(CreateTask(title: "Next", projectKey: "WORK"), as: .user)
        #expect(next.key.description == "WORK-2")
    }

    @Test func getTaskReturnsTheSameTaskForItsKeyAndEveryAlias() async throws {
        let commands = try await setUp()
        _ = try await commands.execute(MoveTaskToProject(task: "ORG-3", projectKey: nil), as: .user)
        _ = try await commands.execute(MoveTaskToProject(task: "T-1", projectKey: "WORK"), as: .user)

        let byKey = try await commands.execute(GetTask(task: "WORK-1"), as: .user)
        let byFirstKey = try await commands.execute(GetTask(task: "ORG-3"), as: .user)
        let byMiddleKey = try await commands.execute(GetTask(task: "t-1"), as: .user)

        #expect(byFirstKey == byKey)
        #expect(byMiddleKey == byKey)
        #expect(byKey.task.allKeys.map(\.description) == ["WORK-1", "ORG-3", "T-1"])
        await #expect(throws: CommandError.notFound("The Task “ORG-4”")) {
            try await commands.execute(GetTask(task: "ORG-4"), as: .user)
        }
    }

    @Test func aCurrentKeyWinsOverAnAliasOfAnotherTask() async throws {
        let commands = try await setUp()
        // ORG-3 moves to WORK; the ORG Project's key then goes to OGR and a new Project takes ORG.
        _ = try await commands.execute(MoveTaskToProject(task: "ORG-3", projectKey: "WORK"), as: .user)
        _ = try await commands.execute(ChangeProjectKey(projectKey: "ORG", newKey: "OGR"), as: .user)
        _ = try await commands.execute(CreateProject(name: "Org two", key: "ORG"), as: .user)

        let fresh = try await commands.execute(CreateTask(title: "Fresh", projectKey: "ORG"), as: .user)

        // The ORG counter went on from 3, so the new Task never takes an old key.
        #expect(fresh.key.description == "ORG-4")
        #expect(try await commands.execute(GetTask(task: "ORG-4"), as: .user).task.id == fresh.id)
        #expect(try await commands.execute(GetTask(task: "ORG-3"), as: .user).task.title == "Three")
    }
}
