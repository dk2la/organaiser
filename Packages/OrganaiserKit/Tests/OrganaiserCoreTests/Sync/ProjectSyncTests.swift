import Foundation
import OrganaiserCore
import Testing

struct ProjectSyncTests {
    @Test func aProjectAndItsTasksCreatedOnOneDeviceAppearOnTheOther() async throws {
        let mac = Device()
        let iPhone = Device()
        _ = try await iPhone.board()

        _ = try await mac.commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await mac.commands.execute(CreateTask(title: "Sketch", projectKey: "ORG"), as: .user)
        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }

        let project = try await iPhone.commands.execute(GetProject(projectKey: "ORG"), as: .user)
        #expect(project.project.name == "Organaiser")
        #expect(project.tasks.map(\.key.description) == ["ORG-1"])
        let next = try await iPhone.commands.execute(CreateTask(title: "Build", projectKey: "ORG"), as: .user)
        #expect(next.key.description == "ORG-2")
    }
}
