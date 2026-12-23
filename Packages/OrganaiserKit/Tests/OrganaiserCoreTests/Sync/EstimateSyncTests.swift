import Foundation
import OrganaiserCore
import Testing

/// Estimates and their settings changed on two devices.
struct EstimateSyncTests {
    private let mac = Device()
    private let iPhone = Device(now: Date(timeIntervalSince1970: 1_800_000_060))

    /// Both devices have the Project ORG with estimates and the Task ORG-1, estimated at 3.
    private func share() async throws {
        _ = try await mac.commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        try await set(on: mac, SetProjectSettings(projectKey: "ORG", usesEstimates: true, estimateScale: .fibonacci))
        _ = try await mac.commands.execute(
            CreateTasks([NewTask(title: "Plan", fields: TaskFields(projectKey: "ORG", estimate: 3))]), as: .user)
        _ = try await iPhone.board()
        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }
    }

    private func set(on device: Device, _ settings: SetProjectSettings) async throws {
        _ = try await device.commands.execute(settings, as: .user)
    }

    private func name(on device: Device) async throws -> String? {
        try await device.commands.execute(GetTask(task: "ORG-1"), as: .user).estimate?.name
    }

    /// Sends each device only what the other one changed.
    private func exchange(_ kindOnMac: TrackerRecordID.Kind, _ kindOnIPhone: TrackerRecordID.Kind) async throws {
        let fromMac = try await mac.store.load().filter { $0.id.kind == kindOnMac }
        let fromIPhone = try await iPhone.store.load().filter { $0.id.kind == kindOnIPhone }
        try await mac.waitForUpdate { await mac.store.receiveRemote(fromIPhone.map { .save($0) }) }
        try await iPhone.waitForUpdate { await iPhone.store.receiveRemote(fromMac.map { .save($0) }) }
    }

    @Test func aValueSetWhileTheOtherDeviceSwitchesEstimatesOffIsKeptForLater() async throws {
        try await share()
        try await set(on: mac, SetProjectSettings(projectKey: "ORG", usesEstimates: false))
        _ = try await iPhone.commands.execute(
            UpdateTasks([TaskUpdate(task: "ORG-1", fields: TaskFields(estimate: 8))]), as: .user)

        try await exchange(.project, .task)

        for device in [mac, iPhone] {
            #expect(try await name(on: device) == nil)
            try await set(on: device, SetProjectSettings(projectKey: "ORG", usesEstimates: true))
            #expect(try await name(on: device) == "8")
        }
    }

    @Test func aValueSetWhileTheOtherDeviceChangesTheScaleKeepsItsPoints() async throws {
        try await share()
        try await set(on: mac, SetProjectSettings(projectKey: "ORG", estimateScale: .linear))
        _ = try await iPhone.commands.execute(
            UpdateTasks([TaskUpdate(task: "ORG-1", fields: TaskFields(estimate: 8))]), as: .user)

        try await exchange(.project, .task)

        for device in [mac, iPhone] {
            #expect(try await name(on: device) == "8")
            #expect(try await device.board().points == 8)
        }
    }
}
