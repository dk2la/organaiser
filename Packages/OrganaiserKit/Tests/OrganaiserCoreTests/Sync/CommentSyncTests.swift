import Foundation
import OrganaiserCore
import Testing

/// Comments and Agents between two devices.
struct CommentSyncTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    /// Both devices know the Task T-1.
    private func devices() async throws -> (mac: Device, iPhone: Device) {
        let mac = Device(now: start)
        let iPhone = Device(now: start.addingTimeInterval(60))
        _ = try await mac.commands.execute(CreateTask(title: "Buy milk"), as: .user)
        _ = try await iPhone.board()
        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }
        return (mac, iPhone)
    }

    private func texts(_ device: Device) async throws -> [String] {
        try await device.commands.execute(ListComments(task: "T-1"), as: .user).map(\.text)
    }

    @Test func commentingOnOneDeviceAndEditingTheTaskOnTheOtherLosesNothing() async throws {
        let (mac, iPhone) = try await devices()
        // Both are offline.
        _ = try await mac.commands.execute(CreateComment(task: "T-1", text: "Two packs"), as: .agent(name: "Claude"))
        _ = try await iPhone.commands.execute(EditTask(task: "T-1", title: "Buy oat milk"), as: .user)
        _ = try await iPhone.commands.execute(CreateComment(task: "T-1", text: "Three"), as: .user)

        // Each uploads only what it changed.
        for (source, target) in [(mac, iPhone), (iPhone, mac)] {
            let records = await source.store.recordsToUpload().filter { record in
                if case .task = record { source.store === iPhone.store } else { true }
            }
            try await target.waitForUpdate { await target.store.receiveRemote(records.map { .save($0) }) }
        }

        var timelines: [[TimelineItem]] = []
        for device in [mac, iPhone] {
            #expect(try await device.taskTitles() == ["Buy oat milk"])
            #expect(try await texts(device) == ["Two packs", "Three"])
            timelines.append(try await device.commands.execute(ListTaskTimeline(task: "T-1"), as: .user).items)
        }
        #expect(timelines[0] == timelines[1])
        #expect(timelines[0].count == 4)
    }

    @Test func aCommentThatArrivesBeforeItsTaskShowsOnceTheTaskIsHere() async throws {
        let mac = Device(now: start)
        let iPhone = Device(now: start)
        _ = try await mac.commands.execute(CreateTask(title: "Buy milk"), as: .user)
        _ = try await mac.commands.execute(CreateComment(task: "T-1", text: "Two packs"), as: .user)
        _ = try await iPhone.commands.execute(CreateNote(title: "Mine"), as: .user)
        let records = await mac.store.recordsToUpload()
        let isComment = { (record: TrackerRecord) in if case .comment = record { true } else { false } }

        try await iPhone.waitForUpdate {
            await iPhone.store.receiveRemote(records.filter(isComment).map { .save($0) })
        }
        // Nothing here is broken by it, not even an undo.
        let entry = try #require(try await iPhone.commands.execute(ListActivityLog(), as: .user).first)
        try await iPhone.commands.execute(UndoChange(entryID: entry.id), as: .user)
        try await iPhone.waitForUpdate {
            await iPhone.store.receiveRemote(records.filter { !isComment($0) }.map { .save($0) })
        }

        #expect(try await texts(iPhone) == ["Two packs"])
    }

    @Test func anEditAndADeletionReachTheOtherDevice() async throws {
        let (mac, iPhone) = try await devices()
        let comment = try await mac.commands.execute(CreateComment(task: "T-1", text: "Two packs"), as: .user)
        _ = try await mac.commands.execute(EditComment(comment: comment.id, text: "Three packs"), as: .user)
        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }
        #expect(try await texts(iPhone) == ["Three packs"])

        try await iPhone.waitForUpdate {
            await iPhone.store.receiveRemote([.delete(TrackerRecord.comment(comment).id)])
        }

        #expect(try await texts(iPhone).isEmpty)
    }

    @Test func anAgentThatConnectedToTheMacIsSuggestedOnTheIPhone() async throws {
        let (mac, iPhone) = try await devices()
        try await mac.commands.noteConnectedAgent(named: "Claude")

        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }

        let list = try await iPhone.commands.execute(ListTaskProperties(), as: .user)
        #expect(list[.agent]?.options.map(\.name) == ["Claude"])
    }
}
