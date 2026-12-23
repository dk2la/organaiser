import Foundation
@testable import OrganaiserCore
import Testing

/// Issues between devices: two Macs that read GitHub, and an iPhone that does not.
struct GitHubIssueSyncTests {
    private func update(_ target: GitHubBed, _ action: () async -> Void) async throws {
        var updates = await target.commands.updates().makeAsyncIterator()
        await action()
        _ = await updates.next()
    }

    private func deliver(
        _ source: GitHubBed, to target: GitHubBed, _ isSent: (TrackerRecord) -> Bool = { _ in true }
    ) async throws {
        let records = await source.store.recordsToUpload().filter(isSent)
        try await update(target) { await target.store.receiveRemote(records.map { .save($0) }) }
    }

    private func set(_ bed: GitHubBed, title: String = "Bug", minute: Double = 1) async throws {
        await bed.set(try bed.issue(7, title, labels: ["bug"], comments: 1, minute: minute))
        await bed.gitHub.set([try bed.comment(1, "Me too")], on: 7, in: GitHubBed.repository)
    }

    private func twoMacs() async throws -> (GitHubBed, GitHubBed) {
        let one = try await GitHubBed.withIssues()
        let two = try await GitHubBed(records: await one.store.recordsToUpload())
        _ = try await two.taken()
        for mac in [one, two] { try await set(mac) }
        return (one, two)
    }

    @Test func twoMacsThatReadTheSameIssueEndUpWithOneTask() async throws {
        let (one, two) = try await twoMacs()
        for mac in [one, two] { try await mac.sync() }

        try await deliver(one, to: two)
        try await deliver(two, to: one)

        for mac in [one, two] {
            #expect(try await mac.taken() == ["WORK-4 Bug"])
            #expect(try await mac.details("WORK-4").labels.count == 1)
            #expect(try await mac.commands.execute(ListComments(task: "WORK-4"), as: .user).count == 1)
            #expect(try await mac.sync().changedTasks == 0)
        }
    }

    /// The other Mac read the issue first, and only its Task has arrived so far.
    @Test func aTaskThatArrivedWithoutTheRestIsTakenOver() async throws {
        let (one, two) = try await twoMacs()
        try await one.sync()
        try await deliver(one, to: two) { $0.gitHubIssue == nil && $0.comment == nil }

        try await two.sync()

        #expect(try await two.taken() == ["WORK-4 Bug"])
        #expect(try await two.commands.execute(ListComments(task: "WORK-4"), as: .user).count == 1)
        #expect(try await two.details("WORK-4").issue?.number == 7)
    }

    /// What says that the issue is known arrived before its Task.
    @Test func whileTheTaskHasNotArrivedNoneIsMade() async throws {
        let (one, two) = try await twoMacs()
        try await one.sync()
        let task = try await one.details("WORK-4").task.id
        try await deliver(one, to: two) { $0.task?.id != task }
        #expect(try await two.sync().newTasks == 0)

        try await deliver(one, to: two)
        try await set(two, title: "Worse bug", minute: 9)
        try await two.sync()
        #expect(try await two.taken() == ["WORK-4 Worse bug"])
    }

    @Test func aMacWithOlderNewsDoesNotBringThemBack() async throws {
        let (one, two) = try await twoMacs()
        try await two.sync()
        try await set(one, title: "Worse bug", minute: 9)
        try await one.sync()
        try await deliver(one, to: two)

        #expect(try await two.sync().changedTasks == 0)
        #expect(try await two.taken() == ["WORK-4 Worse bug"])
    }

    @Test func aTaskDeletedForGoodOnTheIPhoneDoesNotComeBack() async throws {
        let mac = try await GitHubBed.withIssues()
        try await set(mac)
        try await mac.sync()
        let iPhone = try await GitHubBed(records: await mac.store.recordsToUpload())
        let task = try await iPhone.details("WORK-4").task
        try await iPhone.run(DeleteTask(task: "WORK-4"))
        try await iPhone.run(EmptyTrash())

        try await update(mac) { await mac.store.receiveRemote([.delete(TrackerRecord.task(task).id)]) }
        try await set(mac, title: "Worse bug", minute: 9)
        try await mac.sync()

        #expect(try await mac.taken().isEmpty)
    }
}
