import Foundation
import OrganaiserCore
import Testing

struct ProjectTaskKeyTests {
    @Test func tasksInAProjectCountUpFromTheProjectsOwnCounter() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)

        let first = try await commands.execute(CreateTask(title: "Sketch", projectKey: "ORG"), as: .user)
        let loose = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        let second = try await commands.execute(CreateTask(title: "Build", projectKey: "org"), as: .user)

        #expect(first.key.description == "ORG-1")
        #expect(second.key.description == "ORG-2")
        #expect(loose.key.description == "T-1")
        #expect(loose.projectID == nil)
        #expect(first.projectID == second.projectID)
        #expect(first.projectID != nil)
    }

    @Test func eachProjectHasItsOwnCounter() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)

        _ = try await commands.execute(CreateTask(title: "One", projectKey: "ORG"), as: .user)
        let work = try await commands.execute(CreateTask(title: "Two", projectKey: "WORK"), as: .user)

        #expect(work.key.description == "WORK-1")
    }

    @Test func creatingATaskInAnUnknownProjectIsNotFoundAndUsesNoNumber() async throws {
        let commands = makeCommandLayer()

        await #expect(throws: CommandError.notFound("Project XYZ")) {
            try await commands.execute(CreateTask(title: "Lost", projectKey: "XYZ"), as: .user)
        }

        let next = try await commands.execute(CreateTask(title: "Found"), as: .user)
        #expect(next.key.description == "T-1")
    }

    @Test func renamingTheProjectKeepsItsTaskKeys() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Sketch", projectKey: "ORG"), as: .user)

        _ = try await commands.execute(RenameProject(projectKey: "ORG", name: "Organizer"), as: .user)

        let project = try await commands.execute(GetProject(projectKey: "ORG"), as: .user)
        #expect(project.tasks.map(\.key.description) == ["ORG-1"])
    }
}
