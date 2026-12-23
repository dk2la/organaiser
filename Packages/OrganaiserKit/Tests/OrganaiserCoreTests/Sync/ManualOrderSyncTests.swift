import Foundation
import OrganaiserCore
import Testing

/// The Manual order on two devices, and of Tasks from before there was one.
struct ManualOrderSyncTests {
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)

    /// Tasks A to D, created a minute apart by a version without a Manual order.
    private static let oldTasks = "ABCD".enumerated().map { index, title in
        Task(
            id: UUID(), key: TaskKey(prefix: "T", number: index + 1), title: String(title),
            statusID: Status.backlog.id, createdAt: start.addingTimeInterval(Double(index - 10) * 60))
    }

    private static func records(_ tasks: [Task] = oldTasks) -> [TrackerRecord] {
        Status.defaults.map(TrackerRecord.status) + tasks.map(TrackerRecord.task)
    }

    // MARK: Tasks from before

    @Test func tasksFromBeforeAreOldestFirstAndNothingIsSavedForIt() async throws {
        let mac = Device(records: Self.records(Self.oldTasks.reversed()))

        #expect(try await mac.order() == ["A", "B", "C", "D"])
        let stored = try await mac.store.load().filter { $0.id.kind == .task }
        #expect(Set(stored) == Set(Self.oldTasks.map(TrackerRecord.task)))
        #expect(try await mac.commands.execute(ListActivityLog(), as: .user).isEmpty)
    }

    @Test func starterTasksCreatedAtTheSameMomentKeepTheOrderOfTheirKeys() async throws {
        let tasks = (1...12).map { number in
            Task(
                id: UUID(), key: TaskKey(prefix: "T", number: number), title: "\(number)",
                statusID: Status.backlog.id, createdAt: Self.start)
        }
        let mac = Device(records: Self.records(tasks.shuffled()))

        #expect(try await mac.order() == (1...12).map(String.init))
    }

    @Test func aTaskThatArrivesLateLandsWhereItsCreationTimePutsIt() async throws {
        let mac = Device(records: Self.records([Self.oldTasks[0], Self.oldTasks[2], Self.oldTasks[3]]))
        try await mac.reorder(ReorderTasks(["T-4"], to: .top))
        #expect(try await mac.order() == ["D", "A", "C"])

        try await mac.waitForUpdate { await mac.store.receiveRemote([.save(.task(Self.oldTasks[1]))]) }

        #expect(try await mac.order() == ["D", "A", "B", "C"])
    }

    @Test func equalPlacesFallBackToCreationTimeAndId() async throws {
        var tasks = Self.oldTasks
        for index in tasks.indices { tasks[index].manualOrder = "S0000000abcd" }
        tasks[3].createdAt = tasks[2].createdAt
        let last = tasks[2...].sorted { $0.id.uuidString < $1.id.uuidString }.map(\.title)
        let mac = Device(records: Self.records(tasks.reversed()))
        #expect(try await mac.order() == ["A", "B"] + last)

        // Nothing fits between two of them, so it goes after all of them.
        _ = try await mac.commands.execute(CreateTask(title: "E"), as: .user)
        _ = try await mac.commands.execute(CreateTask(title: "F"), as: .user)
        try await mac.reorder(ReorderTasks(["T-6"], after: "T-1"))
        #expect(try await mac.order() == ["A", "B"] + last + ["F", "E"])
    }

    @Test func undoOfAChangeFromBeforeKeepsWorking() async throws {
        var renamed = Self.oldTasks[1]
        renamed.title = "Renamed"
        let entry = OldTrackerData.entry(
            "edit_task", [RecordChange(before: .task(Self.oldTasks[1]), after: .task(renamed))])
        let mac = Device(records: Self.records([Self.oldTasks[0], renamed, Self.oldTasks[2]]) + [.activityEntry(entry)])
        try await mac.reorder(ReorderTasks(["T-3"], after: "T-1"))

        try await mac.commands.execute(UndoChange(entryID: entry.id), as: .user)

        #expect(try await mac.order() == ["A", "C", "B"])
    }

    // MARK: Two devices

    @Test func twoDevicesReorderingOfflineEndUpWithTheSameOrder() async throws {
        let (mac, iPhone) = (Device(records: Self.records()), Device(records: Self.records()))
        try await mac.reorder(ReorderTasks(["T-4"], to: .top))
        try await mac.reorder(ReorderTasks(["T-1"], after: "T-2"))
        try await iPhone.reorder(ReorderTasks(["T-3"], to: .top))

        try await exchange(mac, iPhone)

        let order = try await mac.order()
        #expect(order == (try await iPhone.order()))
        #expect(Set(order.prefix(2)) == ["C", "D"])
        #expect(Array(order.suffix(2)) == ["B", "A"])
    }

    @Test func twoDevicesUsingTheSameSpotGetOneOrderWithRoomInBetween() async throws {
        let (mac, iPhone) = (Device(records: Self.records()), Device(records: Self.records()))
        try await mac.reorder(ReorderTasks(["T-3"], after: "T-1", before: "T-2"))
        try await iPhone.reorder(ReorderTasks(["T-4"], after: "T-1", before: "T-2"))

        try await exchange(mac, iPhone)

        let order = try await mac.order()
        #expect(order == (try await iPhone.order()))
        #expect(order.first == "A" && order.last == "B")

        let new = try await iPhone.commands.execute(CreateTask(title: "New"), as: .user).key.description
        let keys = ["C": "T-3", "D": "T-4"]
        try await iPhone.reorder(ReorderTasks([new], after: keys[order[1]], before: keys[order[2]]))
        #expect(try await iPhone.order() == ["A", order[1], "New", order[2], "B"])
    }
}

private extension Device {
    func order() async throws -> [String] {
        try await commands.execute(ListTasks(), as: .user).groups.flatMap(\.tasks).map(\.title)
    }

    func reorder(_ command: ReorderTasks) async throws {
        _ = try await commands.execute(command, as: .user)
    }
}

/// Gives each device the Tasks the other one changed since `ManualOrderSyncTests` gave both the same records.
private func exchange(_ one: Device, _ other: Device) async throws {
    let changes = try await [one, other].asyncMap { device in
        try await device.store.load().filter {
            if case .task(let task) = $0 { task.manualOrder != nil } else { false }
        }.map(TrackerChange.save)
    }
    try await one.waitForUpdate { await one.store.receiveRemote(changes[1]) }
    try await other.waitForUpdate { await other.store.receiveRemote(changes[0]) }
}

private extension Array {
    func asyncMap<Result>(_ transform: (Element) async throws -> Result) async throws -> [Result] {
        var result: [Result] = []
        for element in self { result.append(try await transform(element)) }
        return result
    }
}
