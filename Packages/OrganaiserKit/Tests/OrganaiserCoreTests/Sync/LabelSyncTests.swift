import Foundation
import OrganaiserCore
import Testing

/// Labels made and changed on two devices.
struct LabelSyncTests {
    private let mac = Device()
    private let iPhone = Device(now: Date(timeIntervalSince1970: 1_800_000_060))

    private func meet() async throws {
        try await mac.waitForUpdate { await deliver(from: iPhone, to: mac) }
        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }
    }

    private func labels(on device: Device) async throws -> [TaskLabel] {
        try await device.commands.execute(ListLabels(), as: .user)
    }

    @Test func aLabelAndItsTasksArriveOnTheOtherDevice() async throws {
        _ = try await iPhone.board()
        let bug = try await mac.commands.label("Bug", .red)
        _ = try await mac.commands.execute(CreateTask(title: "Fix", labels: ["Bug"]), as: .user)

        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }

        #expect(try await labels(on: iPhone) == [bug])
        #expect(try await iPhone.commands.labels(of: "T-1") == ["Bug"])
    }

    @Test func theSameLabelMadeOfflineOnBothDevicesBecomesOne() async throws {
        let first = try await mac.commands.label("Bug", .red)
        _ = try await mac.commands.execute(CreateTask(title: "Mac", labels: ["Bug"]), as: .user)
        try await iPhone.commands.label("bug", .blue)
        _ = try await iPhone.commands.execute(CreateTask(title: "Phone", labels: ["bug"]), as: .user)
        // A label of the same name in another scope is another label.
        _ = try await iPhone.commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        let own = try await iPhone.commands.label("Bug", .green, in: "ORG")

        try await meet()

        for commands in [mac.commands, iPhone.commands, makeCommandLayer(store: mac.store)] {
            #expect(try await commands.execute(ListLabels(), as: .user) == [first, own])
            for task in ["T-1", "T-2"] {
                #expect(try await commands.execute(GetTask(task: task), as: .user).labels == [first])
                #expect(try await commands.execute(GetTask(task: task), as: .user).task.labelIDs == [first.id])
            }
        }
    }

    @Test func mergingChangesNoTaskAndSettles() async throws {
        try await mac.commands.label("Bug")
        try await iPhone.commands.label("Bug")
        let task = try await iPhone.commands.execute(CreateTask(title: "Phone", labels: ["Bug"]), as: .user)
        try await meet()
        let before = Set(try await mac.store.load())

        try await meet()

        #expect(Set(try await mac.store.load()) == before)
        #expect(before.contains(.task(task)))
        #expect(Set(try await iPhone.store.load()) == before)
    }

    @Test func aTaskThatGetsTheMergedLabelLaterShowsTheOneThatTookItOver() async throws {
        let first = try await mac.commands.label("Bug")
        let second = try await iPhone.commands.label("Bug")
        _ = try await iPhone.commands.execute(CreateTask(title: "Phone"), as: .user)
        // The iPhone uses its own label once more before it hears of the merge.
        try await mac.waitForUpdate { await deliver(from: iPhone, to: mac) }
        let late = try await iPhone.commands.update("T-1", TaskFields(addLabels: ["Bug"]))
        #expect(late.labelIDs == [second.id])
        try await mac.waitForUpdate { await mac.store.receiveRemote([.save(.task(late))]) }

        #expect(try await mac.commands.execute(GetTask(task: "T-1"), as: .user).labels == [first])
        // Everything done with the label works for that Task too.
        let entry = try await mac.commands.lastEntry()
        try await mac.commands.update("T-1", TaskFields(addLabels: ["Bug"]))
        #expect(try await mac.commands.lastEntry() == entry)
        let filter = TaskFilter(conditions: [TaskCondition(.label, .includesAny, [second.id.uuidString])])
        #expect(try await mac.commands.execute(ListTasks(ViewQuery(filter: filter)), as: .user).count == 1)
        _ = try await mac.commands.execute(EditLabel(label: second.id.uuidString, name: "Defect"), as: .user)
        #expect(try await mac.commands.labels(of: "T-1") == ["Defect"])
        try await mac.commands.label("Bug")
        #expect(try await mac.commands.labels(of: "T-1") == ["Defect"])
        try await mac.commands.update("T-1", TaskFields(removeLabels: ["Defect"]))
        #expect(try await mac.commands.labels(of: "T-1").isEmpty)
    }

    @Test func threeLabelsWithTheSameNameBecomeTheEarliestInWhateverOrderTheyMeet() async throws {
        let iPad = Device(now: Date(timeIntervalSince1970: 1_800_000_120))
        let first = try await mac.commands.label("Bug")
        try await iPhone.commands.label("Bug")
        try await iPad.commands.label("Bug")
        _ = try await iPad.commands.execute(CreateTask(title: "Pad", labels: ["Bug"]), as: .user)

        try await iPhone.waitForUpdate { await deliver(from: iPad, to: iPhone) }
        try await mac.waitForUpdate { await deliver(from: iPhone, to: mac) }

        #expect(try await labels(on: mac) == [first])
        #expect(try await mac.commands.execute(GetTask(task: "T-1"), as: .user).labels == [first])
    }

    @Test func aTaskThatArrivesBeforeItsLabelWorksAndShowsItOnceItIsHere() async throws {
        _ = try await iPhone.board()
        let bug = try await mac.commands.label("Bug")
        let idea = try await mac.commands.label("Idea")
        _ = try await mac.commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await mac.commands.execute(CreateTask(title: "Fix", projectKey: "ORG", labels: ["Bug"]), as: .user)
        let records = try await mac.store.load()
        let isBug = { (record: TrackerRecord) in record.id.name == bug.id.uuidString }

        try await iPhone.waitForUpdate {
            await iPhone.store.receiveRemote(records.filter { !isBug($0) }.map { .save($0) }, isComplete: false)
        }
        #expect(try await iPhone.commands.labels(of: "ORG-1").isEmpty)
        let unlabeled = TaskFilter(conditions: [TaskCondition(.label, .hasNone)])
        #expect(try await iPhone.commands.execute(ListTasks(ViewQuery(filter: unlabeled)), as: .user).count == 1)
        // Changing the Task meanwhile, even moving it, does not lose the label.
        try await iPhone.commands.update("ORG-1", TaskFields(addLabels: ["Idea"]), clear: [.projectKey])

        try await iPhone.waitForUpdate { await iPhone.store.receiveRemote([.save(.label(bug))]) }

        #expect(try await iPhone.commands.execute(GetTask(task: "ORG-1"), as: .user).labels == [bug, idea])
    }

    @Test func aLabelDeletedOnTheOtherDeviceDisappearsFromTasksChangedHereMeanwhile() async throws {
        let bug = try await mac.commands.label("Bug")
        _ = try await mac.commands.execute(CreateTask(title: "Fix"), as: .user)
        await deliver(from: mac, to: iPhone)
        _ = try await iPhone.board()

        try await mac.commands.execute(DeleteLabel(label: "Bug"), as: .user)
        let deletion = try await mac.commands.lastEntry()
        let changed = try await iPhone.commands.update("T-1", TaskFields(labels: ["Bug"]))
        try await iPhone.waitForUpdate {
            await iPhone.store.receiveRemote([.delete(TrackerRecord.label(bug).id), .save(.activityEntry(deletion))])
        }
        try await mac.waitForUpdate { await mac.store.receiveRemote([.save(.task(changed))]) }

        for device in [mac, iPhone] {
            #expect(try await device.commands.labels(of: "T-1").isEmpty)
            #expect(try await device.commands.execute(ListTasks(ViewQuery(grouping: .label)), as: .user).groups
                .map(\.name) == ["No label"])
        }
        // Undoing the deletion, on either device, gives the label to that Task too.
        try await iPhone.commands.execute(UndoChange(entryID: deletion.id), as: .user)
        #expect(try await iPhone.commands.labels(of: "T-1") == ["Bug"])
    }
}
