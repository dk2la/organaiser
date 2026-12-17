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

    @Test func twoProjectsCreatedOfflineWithTheSameKeyEndUpWithDistinctKeys() async throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let mac = Device(now: start)
        let iPhone = Device(now: start.addingTimeInterval(60))
        // Both devices are offline: each creates a Project ORG with a Task.
        _ = try await mac.commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await mac.commands.execute(CreateTask(title: "Sketch", projectKey: "ORG"), as: .user)
        _ = try await iPhone.commands.execute(CreateProject(name: "Orchard", key: "ORG"), as: .user)
        _ = try await iPhone.commands.execute(CreateTask(title: "Plant trees", projectKey: "ORG"), as: .user)

        try await mac.waitForUpdate { await deliver(from: iPhone, to: mac) }
        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }

        for device in [mac, iPhone] {
            // The earlier Project keeps the key; the later one gets a free key, and its Tasks follow.
            let earlier = try await device.commands.execute(GetProject(projectKey: "ORG"), as: .user)
            #expect(earlier.project.name == "Organaiser")
            #expect(earlier.tasks.map(\.key.description) == ["ORG-1"])
            let later = try await device.commands.execute(GetProject(projectKey: "ORGA"), as: .user)
            #expect(later.project.name == "Orchard")
            #expect(later.tasks.map(\.key.description) == ["ORGA-1"])
        }
        let restarted = makeCommandLayer(store: mac.store)
        let projects = try await restarted.execute(ListProjects(), as: .user)
        #expect(Set(projects.map(\.key)) == ["ORG", "ORGA"])
    }
}
