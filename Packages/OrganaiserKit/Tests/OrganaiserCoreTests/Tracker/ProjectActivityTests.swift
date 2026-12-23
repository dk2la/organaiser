import Foundation
import OrganaiserCore
import Testing

/// Project commands in the Activity log, and undoing them.
struct ProjectActivityTests {
    private func latestEntry(_ commands: CommandLayer) async throws -> ActivityEntry {
        try #require(try await commands.execute(ListActivityLog(), as: .user).first)
    }

    @Test func creatingAProjectIsLoggedWithItsActor() async throws {
        let commands = makeCommandLayer()

        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .agent(name: "Claude"))

        let entry = try await latestEntry(commands)
        #expect(entry.commandName == "create_project")
        #expect(entry.actor == .agent(name: "Claude"))
        #expect(entry.summary == "Created Project ORG “Organaiser”")
    }

    @Test func renamingAProjectIsLoggedAndCanBeUndone() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(RenameProject(projectKey: "ORG", name: "Organizer"), as: .user)
        let rename = try await latestEntry(commands)
        #expect(rename.commandName == "rename_project")
        #expect(rename.summary == "Changed Project ORG “Organizer”")

        try await commands.execute(UndoChange(entryID: rename.id), as: .user)

        #expect(try await commands.execute(ListProjects(), as: .user).map(\.name) == ["Organaiser"])
    }

    @Test func undoingTheCreationOfAnEmptyProjectRemovesIt() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        let created = try await latestEntry(commands)

        try await commands.execute(UndoChange(entryID: created.id), as: .user)

        #expect(try await commands.execute(ListProjects(), as: .user).isEmpty)
    }

    @Test func creatingATaskInAProjectCanBeUndoneAndItsNumberIsNotReused() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Sketch", projectKey: "ORG"), as: .user)
        let created = try await latestEntry(commands)
        #expect(created.summary == "Created Task ORG-1 “Sketch”")

        try await commands.execute(UndoChange(entryID: created.id), as: .user)

        #expect(try await commands.execute(GetProject(projectKey: "ORG"), as: .user).tasks.isEmpty)
        let next = try await commands.execute(CreateTask(title: "Build", projectKey: "ORG"), as: .user)
        #expect(next.key.description == "ORG-2")
    }

    @Test func aProjectThatHasTasksCannotBeUncreated() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        let created = try await latestEntry(commands)
        _ = try await commands.execute(CreateTask(title: "Sketch", projectKey: "ORG"), as: .user)

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(UndoChange(entryID: created.id), as: .user)
        }

        guard case .cannotUndo = error else {
            Issue.record("Expected cannotUndo, got \(String(describing: error))")
            return
        }
        #expect(try await commands.execute(ListProjects(), as: .user).map(\.key) == ["ORG"])
    }

    @Test func redoingAProjectWhoseKeyIsTakenAgainIsRefused() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        let created = try await latestEntry(commands)
        try await commands.execute(UndoChange(entryID: created.id), as: .user)
        let undo = try await latestEntry(commands)
        _ = try await commands.execute(CreateProject(name: "Organic garden", key: "ORG"), as: .user)

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(UndoChange(entryID: undo.id), as: .user)
        }

        guard case .cannotUndo = error else {
            Issue.record("Expected cannotUndo, got \(String(describing: error))")
            return
        }
        #expect(try await commands.execute(ListProjects(), as: .user).map(\.name) == ["Organic garden"])
    }

    @Test func aProjectCanBeCreatedWithStarterTasksInOneUndoableEntry() async throws {
        let commands = makeCommandLayer()

        let project = try await commands.execute(
            CreateProject(name: "Garden", key: "GARDEN", starterTasks: ["Buy seeds", " Dig the beds "]), as: .user)

        let details = try await commands.execute(GetProject(projectKey: "GARDEN"), as: .user)
        #expect(details.project == project)
        #expect(details.tasks.map(\.key.description) == ["GARDEN-1", "GARDEN-2"])
        #expect(details.tasks.map(\.title) == ["Buy seeds", "Dig the beds"])
        let log = try await commands.execute(ListActivityLog(), as: .user)
        #expect(log.map(\.commandName) == ["create_project"])

        try await commands.execute(UndoChange(entryID: try #require(log.first).id), as: .user)

        #expect(try await commands.execute(ListProjects(), as: .user).isEmpty)
        #expect(try await commands.execute(ListTasks(.board()), as: .user).groups.allSatisfy { $0.tasks.isEmpty })
    }

    @Test func anEmptyStarterTaskTitleIsAValidationErrorAndCreatesNothing() async throws {
        let commands = makeCommandLayer()

        await #expect(throws: CommandError.validation(field: "starterTasks", message: "A Task needs a title.")) {
            try await commands.execute(
                CreateProject(name: "Garden", key: "GARDEN", starterTasks: ["Buy seeds", "  "]), as: .user)
        }
        #expect(try await commands.execute(ListProjects(), as: .user).isEmpty)
    }
}
