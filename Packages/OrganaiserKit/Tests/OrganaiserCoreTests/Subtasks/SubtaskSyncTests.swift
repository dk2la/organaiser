import Foundation
import OrganaiserCore
import Testing

/// Subtasks between two devices.
struct SubtaskSyncTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    /// Both devices know T-1, T-2 and T-3, created in this order.
    private func devices() async throws -> (mac: Device, iPhone: Device) {
        let mac = Device(records: (1...3).map { number in
            .task(Task(
                id: UUID(), key: TaskKey(prefix: "T", number: number), title: "Task \(number)",
                statusID: Status.backlog.id, createdAt: start.addingTimeInterval(Double(number))))
        }, now: start.addingTimeInterval(60))
        let iPhone = Device(now: start.addingTimeInterval(60))
        _ = try await iPhone.board()
        _ = try await mac.board()
        try await exchange(mac, iPhone)
        return (mac, iPhone)
    }

    private func exchange(_ source: Device, _ target: Device) async throws {
        try await target.waitForUpdate { await deliver(from: source, to: target) }
    }

    private func setParent(_ parent: String, of task: String, on device: Device) async throws {
        _ = try await device.commands.execute(
            UpdateTasks([TaskUpdate(task: task, fields: TaskFields(parent: parent))]), as: .user)
    }

    private func parents(_ device: Device) async throws -> [String?] {
        var result: [String?] = []
        for task in ["T-1", "T-2", "T-3"] {
            let details = try await device.commands.execute(GetTask(task: task), as: .user)
            result.append(details.parent?.key.description)
        }
        return result
    }

    private func task(_ key: String, on device: Device) async throws -> Task {
        for case .task(let task) in try await device.store.load() where task.key.description == key { return task }
        throw CommandError.notFound(key)
    }

    /// Each device is offline and makes a link that is fine on its own.
    @Test func aLoopMadeByTwoDevicesIsOpenedTheSameWayOnBoth() async throws {
        let (mac, iPhone) = try await devices()
        try await setParent("T-2", of: "T-1", on: mac)
        try await setParent("T-3", of: "T-2", on: mac)
        try await setParent("T-1", of: "T-3", on: iPhone)
        let fromMac = try await [task("T-1", on: mac), task("T-2", on: mac)].map { TrackerChange.save(.task($0)) }
        let fromIPhone = TrackerChange.save(.task(try await task("T-3", on: iPhone)))

        try await mac.waitForUpdate { await mac.store.receiveRemote([fromIPhone]) }
        try await iPhone.waitForUpdate { await iPhone.store.receiveRemote(fromMac) }

        for device in [mac, iPhone] {
            // The first Task is the top, and the rest hangs below it.
            #expect(try await parents(device) == [nil, "T-3", "T-1"])
            #expect(try await device.taskTitles() == ["Task 1", "Task 2", "Task 3"])
        }
        // It is saved: detaching the others later does not bring the lost link back.
        for device in [mac, iPhone] {
            _ = try await device.commands.execute(
                UpdateTasks([TaskUpdate(task: "T-3", clear: [.parent])]), as: .user)
            #expect(try await parents(device) == [nil, "T-3", nil])
            #expect(try await task("T-1", on: device).parentID == nil)
        }
    }

    /// While more is on its way nothing is repaired, but reading, moving and deleting still end.
    @Test func aLoopDuringAFetchDoesNotHoldAnythingUp() async throws {
        let (mac, _) = try await devices()
        try await setParent("T-1", of: "T-2", on: mac)
        var one = try await task("T-1", on: mac)
        one.parentID = try await task("T-2", on: mac).id
        let changed = one

        try await mac.waitForUpdate {
            await mac.store.receiveRemote([.save(.task(changed))], isComplete: false)
        }

        #expect(try await parents(mac) == [nil, "T-1", nil])
        #expect(try await task("T-1", on: mac).parentID != nil)
        let view = try await mac.commands.execute(ListTasks(ViewQuery(grouping: .parent)), as: .user)
        #expect(view.outline == ["Task 1: Task 2", "No parent: Task 1, Task 3"])
        _ = try await mac.commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        _ = try await mac.commands.execute(MoveTaskToProject(task: "T-1", projectKey: "WORK"), as: .user)
        _ = try await mac.commands.execute(DeleteTask(task: "WORK-1"), as: .user)
        #expect(try await mac.commands.execute(ListTrash(), as: .user).map(\.taskCount) == [1])
    }

    @Test func aSubtaskThatArrivesBeforeItsParentShowsAndFindsItLater() async throws {
        let (mac, iPhone) = try await devices()
        let parent = try await mac.commands.execute(CreateTask(title: "Parent"), as: .user)
        let subtask = try await mac.commands.execute(CreateTask(title: "Subtask", parent: "T-4"), as: .user)

        try await iPhone.waitForUpdate { await iPhone.store.receiveRemote([.save(.task(subtask))]) }
        let alone = try await iPhone.commands.execute(GetTask(task: "T-5"), as: .user)
        #expect(alone.parent == nil)
        // Changing it meanwhile does not cut the link.
        _ = try await iPhone.commands.execute(EditTask(task: "T-5", title: "Renamed"), as: .user)
        _ = try await iPhone.commands.execute(UndoLastChange(), as: .user)

        try await iPhone.waitForUpdate { await iPhone.store.receiveRemote([.save(.task(parent))]) }
        let found = try await iPhone.commands.execute(GetTask(task: "T-5"), as: .user)
        #expect(found.parent?.title == "Parent")
    }

    @Test func aSubtaskAddedWhileTheOtherDeviceDeletesItsParentIsKept() async throws {
        let (mac, iPhone) = try await devices()
        let one = try await mac.commands.execute(DeleteTask(task: "T-1"), as: .user)
        let subtask = try await iPhone.commands.execute(CreateTask(title: "Subtask", parent: "T-1"), as: .user)

        try await iPhone.waitForUpdate { await iPhone.store.receiveRemote([.save(.task(one))]) }
        try await mac.waitForUpdate { await mac.store.receiveRemote([.save(.task(subtask))]) }

        for device in [mac, iPhone] {
            #expect(try await device.taskTitles() == ["Task 2", "Task 3", "Subtask"])
            #expect(try await device.commands.execute(GetTask(task: "T-4"), as: .user).parent == nil)
            _ = try await device.commands.execute(RestoreFromTrash(item: one.id), as: .user)
            #expect(try await device.commands.execute(GetTask(task: "T-4"), as: .user).parent?.title == "Task 1")
        }
    }
}
