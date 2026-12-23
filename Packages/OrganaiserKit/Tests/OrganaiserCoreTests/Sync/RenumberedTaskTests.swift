import Foundation
import OrganaiserCore
import Testing

/// Both devices handed out the same Task key offline: the later Task gets a new key and its old key
/// stays valid as an alias, unless another Task holds it.
struct RenumberedTaskTests {
    @Test func aRenumberedTaskKeepsItsOldKeyAsAnAliasOnBothDevices() async throws {
        let (mac, iPhone) = try await devicesAfterAKeyClash()

        for device in [mac, iPhone] {
            let renumbered = try await device.commands.execute(GetTask(task: "T-2"), as: .user).task
            #expect(renumbered.title == "Written on the iPhone")
            #expect(renumbered.aliases?.map(\.description) == ["T-1"])
            let found = try await device.commands.execute(SearchTasks(text: "T-1"), as: .user)
            #expect(Set(found.map(\.task.title)) == ["Written on the Mac", "Written on the iPhone"])
        }
    }

    @Test func theOldKeyMeansTheTaskThatHoldsItAlsoWhileThatTaskIsInTrash() async throws {
        let (mac, iPhone) = try await devicesAfterAKeyClash()

        for device in [mac, iPhone] {
            #expect(try await device.title(of: "T-1") == "Written on the Mac")
            _ = try await device.commands.execute(DeleteTask(task: "T-1"), as: .user)
            await #expect(throws: CommandError.inTrash("Task T-1 “Written on the Mac”")) {
                try await device.commands.execute(EditTask(task: "T-1", title: "Wrong Task"), as: .user)
            }
        }
    }

    @Test func theOldKeyStillMeansTheEarlierTaskAfterThatTaskMovedToAProject() async throws {
        let (mac, iPhone) = try await devicesAfterAKeyClash()

        for device in [mac, iPhone] {
            _ = try await device.commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
            _ = try await device.commands.execute(MoveTaskToProject(task: "T-1", projectKey: "WORK"), as: .user)
            #expect(try await device.title(of: "T-1") == "Written on the Mac")
        }
    }

    @Test func theOldKeyFindsTheRenumberedTaskOnceNoOtherTaskHoldsIt() async throws {
        let (mac, iPhone) = try await devicesAfterAKeyClash()

        for device in [mac, iPhone] {
            _ = try await device.commands.execute(DeleteTask(task: "T-1"), as: .user)
            _ = try await device.commands.execute(EmptyTrash(), as: .user)
            #expect(try await device.title(of: "T-1") == "Written on the iPhone")
        }
    }

    @Test func aClashIsSettledOnlyOnceEverythingInICloudIsKnown() async throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let iPhone = Device(now: start)
        _ = try await iPhone.commands.execute(CreateTask(title: "iPhone 1"), as: .user)
        let first = try await iPhone.store.load()
        _ = try await iPhone.commands.execute(CreateTask(title: "iPhone 2"), as: .user)
        let rest = Set(try await iPhone.store.load()).subtracting(first)
        let mac = Device(now: start.addingTimeInterval(-60))
        _ = try await mac.commands.execute(CreateTask(title: "Mac"), as: .user)

        // The first fetch on the Mac comes in two batches. T-2 is taken, but the first does not say so.
        try await mac.waitForUpdate { await mac.store.receiveRemote(first.map { .save($0) }, isComplete: false) }
        _ = try await mac.board()
        try await mac.waitForUpdate { await mac.store.receiveRemote(rest.map { .save($0) }) }

        #expect(try await mac.title(of: "T-1") == "Mac")
        #expect(try await mac.title(of: "T-2") == "iPhone 2")
        let renumbered = try await mac.commands.execute(GetTask(task: "T-3"), as: .user).task
        #expect(renumbered.title == "iPhone 1")
        #expect(renumbered.aliases?.map(\.description) == ["T-1"])
    }

    /// The Mac's T-1 is a minute older than the iPhone's, so the iPhone's Task becomes T-2.
    private func devicesAfterAKeyClash() async throws -> (mac: Device, iPhone: Device) {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let mac = Device(now: start)
        let iPhone = Device(now: start.addingTimeInterval(60))
        _ = try await mac.commands.execute(CreateTask(title: "Written on the Mac"), as: .user)
        _ = try await iPhone.commands.execute(CreateTask(title: "Written on the iPhone"), as: .user)
        try await mac.waitForUpdate { await deliver(from: iPhone, to: mac) }
        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }
        return (mac, iPhone)
    }
}

private extension Device {
    func title(of reference: String) async throws -> String {
        try await commands.execute(GetTask(task: reference), as: .user).task.title
    }
}
