import Foundation
import OrganaiserCore
import Testing

/// Links between devices: two Macs that read GitHub, and an iPhone that does not.
struct GitHubLinkSyncTests {
    private func update(_ target: GitHubBed, _ action: () async -> Void) async throws {
        var updates = await target.commands.updates().makeAsyncIterator()
        await action()
        _ = await updates.next()
    }

    private func deliver(_ source: GitHubBed, to target: GitHubBed) async throws {
        let records = await source.store.recordsToUpload()
        try await update(target) { await target.store.receiveRemote(records.map { .save($0) }) }
    }

    /// Two devices with the same Tasks and the same repository.
    private func twoMacs() async throws -> (GitHubBed, GitHubBed) {
        let one = try await GitHubBed()
        let two = try await GitHubBed(records: await one.store.recordsToUpload())
        _ = try await two.links("WORK-1")
        return (one, two)
    }

    @Test func twoMacsThatFindTheSamePullRequestEndUpWithOneLink() async throws {
        let (one, two) = try await twoMacs()
        for mac in [one, two] {
            await mac.set(try mac.pullRequest(1, branch: "work-1"))
            try await mac.refresh()
        }
        #expect(try await one.links("WORK-1") == two.links("WORK-1"))

        try await deliver(one, to: two)
        try await deliver(two, to: one)

        for mac in [one, two] {
            #expect(try await mac.numbers("WORK-1") == [1])
            #expect(try await mac.refresh().changedLinks == 0)
        }
    }

    /// One Mac has older news of the pull request and must not put them back.
    @Test func aMacWithOlderNewsDoesNotOverwriteTheLink() async throws {
        let (one, two) = try await twoMacs()
        await two.set(try two.pullRequest(1, branch: "work-1"))
        try await two.refresh()
        await one.set(try one.pullRequest(1, branch: "work-1", state: .merged, minute: 5))
        try await one.refresh()

        try await deliver(one, to: two)

        #expect(try await two.refresh().changedLinks == 0)
        #expect(try await two.links("WORK-1").first?.state.known == .merged)
    }

    /// The Mac writes the link at the moment the user removes it on the iPhone.
    @Test func aLinkRemovedOnAnotherDeviceStaysRemoved() async throws {
        let mac = try await GitHubBed()
        await mac.set(try mac.pullRequest(1, branch: "work-1"))
        try await mac.refresh()
        let iPhone = try await GitHubBed(records: await mac.store.recordsToUpload())
        let link = try #require(try await iPhone.links("WORK-1").first)

        _ = try await iPhone.commands.execute(RemoveGitHubLink(link: link.id), as: .user)
        await mac.set(try mac.pullRequest(1, branch: "work-1", state: .merged, minute: 5))
        try await mac.refresh()
        try await deliver(mac, to: iPhone)
        #expect(try await iPhone.links("WORK-1").isEmpty)
        try await deliver(iPhone, to: mac)
        try await mac.refresh()
        #expect(try await mac.links("WORK-1").isEmpty)
    }
}
