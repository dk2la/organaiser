import Foundation
import OrganaiserCore
import Testing

struct TrashProjectTests {
    /// A Project ORG with Tasks ORG-1 and ORG-2 and a Note, plus an untriaged Task T-1.
    private func makeProject() async throws -> (CommandLayer, Project) {
        let commands = makeCommandLayer()
        let project = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Design", projectKey: "ORG"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Build", projectKey: "ORG"), as: .user)
        _ = try await commands.execute(CreateNote(title: "Roadmap", projectKey: "ORG"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        return (commands, project)
    }

    @Test func deletingAProjectMovesItWithItsTasksAndNotesToTrash() async throws {
        let (commands, project) = try await makeProject()

        _ = try await commands.execute(DeleteProject(projectKey: "org"), as: .user)

        #expect(try await commands.execute(ListProjects(), as: .user).isEmpty)
        let board = try await commands.execute(ListTasks(.board()), as: .user)
        #expect(board.groups.flatMap(\.tasks).map(\.title) == ["Buy milk"])
        #expect(try await commands.execute(ListNotes(), as: .user).isEmpty)
        let trash = try await commands.execute(ListTrash(), as: .user)
        #expect(trash == [TrashEntry(
            id: project.id, kind: .project, title: "Organaiser", key: "ORG",
            deletedAt: Date(timeIntervalSince1970: 1_800_000_000), taskCount: 2, noteCount: 1)])
        await #expect(throws: CommandError.inTrash("Project ORG “Organaiser”")) {
            try await commands.execute(GetProject(projectKey: "ORG"), as: .user)
        }
        await #expect(throws: CommandError.inTrash("Project ORG “Organaiser”")) {
            try await commands.execute(CreateTask(title: "More", projectKey: "ORG"), as: .user)
        }
    }

    @Test func restoringAProjectBringsBackItsTasksAndNotes() async throws {
        let (commands, project) = try await makeProject()
        _ = try await commands.execute(DeleteProject(projectKey: "ORG"), as: .user)

        _ = try await commands.execute(RestoreFromTrash(item: project.id), as: .user)

        let details = try await commands.execute(GetProject(projectKey: "ORG"), as: .user)
        #expect(details.tasks.map(\.key.description) == ["ORG-1", "ORG-2"])
        #expect(details.notes.map(\.title) == ["Roadmap"])
        #expect(try await commands.execute(ListTrash(), as: .user).isEmpty)
    }

    @Test func aTaskDeletedBeforeItsProjectStaysInTrashWhenTheProjectIsRestored() async throws {
        let (commands, project) = try await makeProject()
        _ = try await commands.execute(DeleteTask(task: "ORG-2"), as: .user)
        _ = try await commands.execute(DeleteProject(projectKey: "ORG"), as: .user)

        let trash = try await commands.execute(ListTrash(), as: .user)
        #expect(Set(trash.map(\.readableName)) == ["Project ORG “Organaiser”", "Task ORG-2 “Build”"])
        #expect(trash.first { $0.kind == .project }?.taskCount == 1)

        _ = try await commands.execute(RestoreFromTrash(item: project.id), as: .user)

        let details = try await commands.execute(GetProject(projectKey: "ORG"), as: .user)
        #expect(details.tasks.map(\.key.description) == ["ORG-1"])
        #expect(try await commands.execute(ListTrash(), as: .user).map(\.readableName) == ["Task ORG-2 “Build”"])
    }

    @Test func aTaskWhoseProjectIsInTrashCannotBeRestoredOnItsOwn() async throws {
        let (commands, _) = try await makeProject()
        let task = try await commands.execute(DeleteTask(task: "ORG-2"), as: .user)
        _ = try await commands.execute(DeleteProject(projectKey: "ORG"), as: .user)

        await #expect(throws: CommandError.validation(
            field: "item",
            message: "Task ORG-2 “Build” cannot be restored on its own: its Project ORG is in Trash. "
                + "Restore the Project instead.")) {
            try await commands.execute(RestoreFromTrash(item: task.id), as: .user)
        }
    }

    @Test func aProjectInTrashKeepsItsKey() async throws {
        let (commands, _) = try await makeProject()
        _ = try await commands.execute(DeleteProject(projectKey: "ORG"), as: .user)

        await #expect(throws: CommandError.projectKeyInUse("ORG")) {
            try await commands.execute(CreateProject(name: "Other", key: "org"), as: .user)
        }
    }

    @Test func deletingAProjectPermanentlyDeletesItsTasksAndNotesAndFreesItsKey() async throws {
        let (commands, project) = try await makeProject()
        _ = try await commands.execute(DeleteTask(task: "ORG-2"), as: .user)
        _ = try await commands.execute(DeleteProject(projectKey: "ORG"), as: .user)

        _ = try await commands.execute(DeleteFromTrash(item: project.id), as: .user)

        #expect(try await commands.execute(ListTrash(), as: .user).isEmpty)
        _ = try await commands.execute(CreateProject(name: "Organaiser again", key: "ORG"), as: .user)
        let next = try await commands.execute(CreateTask(title: "Restart", projectKey: "ORG"), as: .user)
        #expect(next.key.description == "ORG-3")
        let details = try await commands.execute(GetProject(projectKey: "ORG"), as: .user)
        #expect(details.tasks.map(\.title) == ["Restart"])
        #expect(details.notes.isEmpty)
    }
}
