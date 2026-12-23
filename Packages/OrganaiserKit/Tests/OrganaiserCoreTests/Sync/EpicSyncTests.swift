import Foundation
import OrganaiserCore
import Testing

/// Epics, milestones and Tasks changed on two devices.
struct EpicSyncTests {
    private let mac = Device()
    private let iPhone = Device(now: Date(timeIntervalSince1970: 1_800_000_060))

    /// Both devices have the data of `CommandLayer.withEpics`.
    private func share() async throws {
        _ = try await CommandLayer.withEpics(mac.commands)
        await deliver(from: mac, to: iPhone)
        _ = try await iPhone.board()
    }

    private func meet() async throws {
        try await mac.waitForUpdate { await deliver(from: iPhone, to: mac) }
        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }
    }

    private func task(_ key: String = "ORG-1", on device: Device) async throws -> Task {
        try #require(try await device.store.load().compactMap { record in
            if case .task(let task) = record, task.key.description == key { task } else { nil }
        }.first)
    }

    @Test func anEpicItsMilestonesAndItsTasksArriveOnTheOtherDevice() async throws {
        _ = try await iPhone.board()
        _ = try await CommandLayer.withEpics(mac.commands)
        try await mac.commands.update("ORG-1", TaskFields(epic: "Launch", milestone: "Beta"))

        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }

        #expect(try await iPhone.commands.epicOutline() == mac.commands.epicOutline())
        #expect(try await iPhone.commands.place(of: "ORG-1") == "Launch / Beta")
        #expect(try await iPhone.commands.epicDetails("Launch").progress == TaskProgress(completed: 0, total: 1))
    }

    @Test func anEpicFromOneDeviceAndAMilestoneFromTheOtherStillGiveAValidTask() async throws {
        try await share()
        let other = try await mac.commands.update("ORG-1", TaskFields(epic: "Polish"))
        var mixed = try await iPhone.commands.update("ORG-1", TaskFields(epic: "Launch", milestone: "Beta"))
        // What merging the two changes field by field gives.
        mixed.epicID = other.epicID

        for device in [mac, iPhone] {
            try await device.waitForUpdate { await device.store.receiveRemote([.save(.task(mixed))]) }

            #expect(try await device.commands.place(of: "ORG-1") == "Polish / -")
            let view = try await device.commands.execute(ListTasks(ViewQuery(grouping: .milestone)), as: .user)
            #expect(view.groups.map(\.name) == ["No milestone"])
            #expect(view.groups[0].tasks.map(\.milestoneID) == [nil])
            #expect(try await device.commands.epicDetails("Launch").milestones[1].progress == nil)
            // Any later choice is valid too.
            try await device.commands.update("ORG-1", TaskFields(milestone: "Beta"))
            #expect(try await device.commands.place(of: "ORG-1") == "Polish / Beta")
        }
    }

    @Test func aTaskPutIntoAMilestoneWhileItMovesToAnotherEpicStaysValid() async throws {
        try await share()
        _ = try await mac.commands.execute(MoveMilestone(milestone: "Alpha", toEpic: "Polish"), as: .user)
        try await iPhone.commands.update("ORG-1", TaskFields(milestone: "Alpha"))
        let changed = try await task(on: iPhone)

        try await mac.waitForUpdate { await mac.store.receiveRemote([.save(.task(changed))]) }

        #expect(try await mac.commands.place(of: "ORG-1") == "Launch / -")
    }

    @Test func aTaskMovedToAnotherProjectWhileItGotAnEpicShowsNoneOfTheOldProject() async throws {
        try await share()
        let launch = try await mac.commands.update("ORG-1", TaskFields(epic: "Launch", milestone: "Beta"))
        var moved = try await iPhone.commands.execute(MoveTaskToProject(task: "ORG-1", projectKey: "WORK"), as: .user)
        (moved.epicID, moved.milestoneID) = (launch.epicID, launch.milestoneID)

        try await mac.waitForUpdate { await mac.store.receiveRemote([.save(.task(moved))]) }

        #expect(try await mac.commands.place(of: "ORG-1") == "- / -")
        #expect(try await mac.commands.epicDetails("Launch").progress == nil)
    }

    @Test func aTaskThatArrivesBeforeItsEpicShowsItOnceItIsHere() async throws {
        _ = try await iPhone.board()
        _ = try await CommandLayer.withEpics(mac.commands)
        try await mac.commands.update("ORG-1", TaskFields(epic: "Launch", milestone: "Beta"))
        let records = try await mac.store.load()
        let late = records.filter { [.epic, .milestone].contains($0.id.kind) }

        try await iPhone.waitForUpdate {
            await iPhone.store.receiveRemote(
                records.filter { !late.contains($0) }.map { .save($0) }, isComplete: false)
        }
        #expect(try await iPhone.commands.place(of: "ORG-1") == "- / -")
        // Changing the Task meanwhile does not lose them.
        try await iPhone.commands.update("ORG-1", TaskFields(priority: .high))
        // Milestones first.
        for kind in [TrackerRecordID.Kind.milestone, .epic] {
            try await iPhone.waitForUpdate {
                await iPhone.store.receiveRemote(late.filter { $0.id.kind == kind }.map { .save($0) })
            }
        }

        #expect(try await iPhone.commands.place(of: "ORG-1") == "Launch / Beta")
    }

    @Test func aMilestoneAddedToAnEpicDeletedOnTheOtherDeviceIsHiddenAndComesBackWithIt() async throws {
        try await share()
        let launch = try await mac.commands.epicDetails("Launch").epic
        try await mac.commands.execute(DeleteEpic(epic: "Launch"), as: .user)
        let deletion = try await mac.commands.lastEntry()
        _ = try await iPhone.commands.execute(CreateMilestone(epic: "Launch", name: "RC"), as: .user)
        let deleted = deletion.changes.compactMap(\.before?.id)

        try await iPhone.waitForUpdate {
            await iPhone.store.receiveRemote(deleted.map { .delete($0) } + [.save(.activityEntry(deletion))])
        }

        #expect(deleted.contains(TrackerRecord.epic(launch).id))
        #expect(try await iPhone.commands.epicOutline("ORG") == ["Polish: Beta, Final"])
        // Other changes can still be undone, and so can the deletion.
        try await iPhone.commands.epic("New")
        try await iPhone.commands.undoLastEntry()
        try await iPhone.commands.execute(UndoChange(entryID: deletion.id), as: .user)
        #expect(try await iPhone.commands.epicOutline("ORG") == ["Launch: Alpha, Beta, RC", "Polish: Beta, Final"])
    }

    @Test func theSameEpicMadeOnBothDevicesStaysTwoAndBothAgreeOnTheOrder() async throws {
        try await share()
        try await mac.commands.epic("Sync", milestones: ["One"])
        try await iPhone.commands.epic("sync", milestones: ["Two"])
        try await iPhone.commands.update("ORG-1", TaskFields(epic: "sync"))

        try await meet()

        // An epic has a text, days and milestones of its own, so unlike labels they are not made one.
        for device in [mac, iPhone] {
            #expect(try await device.commands.epicOutline("ORG").suffix(2) == ["Sync: One", "sync: Two"])
            #expect(try await device.commands.place(of: "ORG-1") == "sync / -")
            #expect(await message { try await device.commands.epicDetails("Sync") }?
                .hasPrefix("Several epics are named “Sync”: Project ORG (") == true)
        }
        // They do not keep the user from undoing something else.
        try await mac.commands.epic("Later")
        try await mac.commands.undoLastEntry()
    }

    @Test func epicsMovedToTheSamePlaceOnBothDevicesHaveOneOrder() async throws {
        try await share()
        try await mac.commands.epic("Third")
        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }
        // Each device moves another epic to the top; only that one changes.
        let polish = try await mac.commands.execute(MoveEpic(epic: "Polish", position: 0), as: .user)[0]
        let third = try await iPhone.commands.execute(MoveEpic(epic: "Third", position: 0), as: .user)[0]
        try await mac.waitForUpdate { await mac.store.receiveRemote([.save(.epic(third))]) }
        try await iPhone.waitForUpdate { await iPhone.store.receiveRemote([.save(.epic(polish))]) }

        let onMac = try await mac.commands.epicOutline("ORG")
        #expect(try await iPhone.commands.epicOutline("ORG") == onMac)
        #expect(onMac.last == "Launch: Alpha, Beta")
    }
}
