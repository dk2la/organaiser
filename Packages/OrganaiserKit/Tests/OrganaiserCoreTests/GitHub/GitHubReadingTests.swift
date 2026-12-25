import Foundation
@testable import OrganaiserCore
import Testing

/// Connecting repositories, and when and how the Mac reads them.
struct GitHubReadingTests {
    // MARK: Repositories

    @Test(arguments: [
        ("dk2la/organaiser", "dk2la/organaiser"), (" dk2la/organaiser ", "dk2la/organaiser"),
        ("https://github.com/dk2la/organaiser", "dk2la/organaiser"),
        ("https://www.github.com/dk2la/organaiser.git", "dk2la/organaiser"),
        ("https://github.com/dk2la/organaiser/pulls?q=is%3Aopen", "dk2la/organaiser"),
        ("git@github.com:dk2la/organaiser.git", "dk2la/organaiser"), ("github.com/dk2la/a.b_c", "dk2la/a.b_c"),
        ("organaiser", nil), ("https://gitlab.com/dk2la/organaiser", nil), ("dk2la/..", nil), ("a b/c", nil),
        ("dk2la/organaiser/x", nil), ("https://github.com/dk2la", nil), ("", nil)
    ])
    func aRepositoryIsReadFromItsNameOrAddress(text: String, expected: String?) {
        #expect(GitHubRepository(text)?.description == expected)
    }

    @Test func aProjectIsConnectedToSeveralRepositoriesEachOnce() async throws {
        let bed = try await GitHubBed()
        let same = try await bed.commands.execute(
            ConnectRepository(projectKey: "work", repository: "https://github.com/DK2LA/Organaiser"), as: .user)
        #expect(same.repository == "dk2la/organaiser")
        _ = try await bed.commands.execute(ConnectRepository(projectKey: "WORK", repository: "dk2la/site"), as: .user)
        let names = {
            try await bed.commands.execute(ListRepositories(projectKey: "WORK"), as: .user).map(\.repository)
        }
        #expect(try await names() == ["dk2la/organaiser", "dk2la/site"])
        #expect(try await bed.log().first?.summary == "Connected the repository “dk2la/site”")

        _ = try await bed.commands.execute(
            DisconnectRepository(projectKey: "WORK", repository: "dk2la/SITE"), as: .user)
        #expect(try await names() == ["dk2la/organaiser"])
        _ = try await bed.commands.execute(UndoLastChange(), as: .user)
        #expect(try await names() == ["dk2la/organaiser", "dk2la/site"])

        await #expect(throws: CommandError.self) {
            _ = try await bed.commands.execute(ConnectRepository(projectKey: "WORK", repository: "nope"), as: .user)
        }
    }

    @Test func linksStayWhenTheRepositoryIsDisconnected() async throws {
        let bed = try await GitHubBed()
        await bed.set(try bed.pullRequest(1, branch: "work-1"))
        try await bed.refresh()
        _ = try await bed.commands.execute(
            DisconnectRepository(projectKey: "WORK", repository: "dk2la/organaiser"), as: .user)
        let requests = await bed.gitHub.requestCount

        #expect(try await bed.refresh().repositories.isEmpty)

        #expect(await bed.gitHub.requestCount == requests)
        #expect(try await bed.numbers("WORK-1") == [1])
    }

    @Test func aProjectInTrashIsNotRead() async throws {
        let bed = try await GitHubBed()
        _ = try await bed.commands.execute(DeleteProject(projectKey: "WORK"), as: .user)
        try await bed.refresh()
        #expect(await bed.gitHub.requestCount == 0)
    }

    // MARK: Where GitHub is read

    @Test func aDeviceThatDoesNotReadGitHubSaysSo() async throws {
        let commands = makeCommandLayer()
        await #expect(throws: CommandError.gitHub(.onlyOnMac)) {
            _ = try await commands.execute(RefreshGitHub(), as: .user)
        }
    }

    @Test func nothingIsReadBeforeEverythingArrivedFromICloud() async throws {
        let bed = try await GitHubBed(isSyncing: true)
        await bed.set(try bed.pullRequest(1, branch: "work-1"))
        await #expect(throws: CommandError.gitHub(.waitingForICloud)) { try await bed.refresh() }
        #expect(await bed.gitHub.requestCount == 0)
        await bed.store.receiveRemote([])
        try await bed.refresh()
        #expect(try await bed.numbers("WORK-1") == [1])
    }

    // MARK: Problems

    @Test func aProblemIsReportedForEachRepositoryAndGoesAway() async throws {
        let bed = try await GitHubBed()
        _ = try await bed.commands.execute(ConnectRepository(projectKey: "WORK", repository: "dk2la/gone"), as: .user)
        await bed.set(try bed.pullRequest(1, branch: "work-1"))

        let partly = try await bed.refresh()
        #expect(partly.repositories.map(\.repository) == ["dk2la/gone", "dk2la/organaiser"])
        #expect(partly.repositories[0].problem?.contains("no repository dk2la/gone") == true)
        #expect(partly.repositories[1].problem == nil)
        #expect(partly.repositories[1].readAt == bed.clock.now)
        #expect(partly.changedLinks == 1)

        await bed.gitHub.fail(with: .tokenRejected)
        let refused = try await bed.refresh()
        #expect(refused.repositories.allSatisfy { $0.needsToken && $0.problem?.contains("expired") == true })
        #expect(try await bed.numbers("WORK-1") == [1])

        await bed.gitHub.fail(with: nil)
        #expect(try await bed.refresh().repositories[1].problem == nil)
    }

    @Test func aRejectedTokenOrALimitStopsAllRequestsOfTheRound() async throws {
        let bed = try await GitHubBed()
        _ = try await bed.commands.execute(ConnectRepository(projectKey: "WORK", repository: "dk2la/site"), as: .user)
        await bed.gitHub.fail(with: .rateLimited(.primary, retryAt: bed.clock.now + 3600))

        let limited = try await bed.refresh()
        #expect(await bed.gitHub.requestCount == 1)
        #expect(limited.repositories.map(\.nextTry) == Array(repeating: bed.clock.now + 3540, count: 2))
        // Not even when somebody asks for it.
        try await bed.refresh()
        #expect(await bed.gitHub.requestCount == 1)
    }

    // MARK: The poller

    private func poller(_ bed: GitHubBed, syncs: Counter = Counter()) -> GitHubPoller {
        GitHubPoller(commands: bed.commands, clock: bed.clock) { await syncs.add() }
    }

    @Test func thePollerLinksEverythingAndThenAsksOnlyWhenItIsDue() async throws {
        let bed = try await GitHubBed()
        await bed.gitHub.set(try (1...130).map { try bed.pullRequest($0, branch: "work-1") }, in: GitHubBed.repository)
        let syncs = Counter(), poller = poller(bed, syncs: syncs)

        await poller.poll(after: nil)
        #expect(try await bed.links("WORK-1").count == 130)
        #expect(await bed.gitHub.requestCount == 2)
        let last = bed.clock.now

        bed.clock.advance(by: 30)
        await poller.poll(after: last)
        #expect(await bed.gitHub.requestCount == 2)
        bed.clock.advance(by: 30)
        await poller.poll(after: last)
        #expect(await bed.gitHub.requestCount == 4)
        #expect(await syncs.number == 1)
        // The Mac slept.
        bed.clock.advance(by: 3600)
        await poller.poll(after: last)
        #expect(await syncs.number == 2)
    }

    @Test func thePollerSlowsDownOnErrors() async throws {
        let bed = try await GitHubBed()
        await bed.gitHub.fail(with: .unreachable)
        let poller = poller(bed)
        for _ in 0..<10 {
            await poller.poll(after: bed.clock.now)
            bed.clock.advance(by: 60)
        }
        // After 0, 2 and 6 minutes; the next one after 14.
        #expect(await bed.gitHub.requestCount == 3)
    }

    @Test func withoutARepositoryThePollerDoesNothing() async throws {
        let bed = try await GitHubBed(connected: false)
        let syncs = Counter()
        await poller(bed, syncs: syncs).poll(after: nil)
        #expect(await bed.gitHub.requestCount == 0)
        #expect(await syncs.number == 0)
    }

    /// After a break the state of now counts, and nothing that happened meanwhile is missed.
    @Test func afterARestartItGoesOnWhereItStopped() async throws {
        let progress = InMemoryGitHubProgressStore()
        let bed = try await GitHubBed(progress: progress)
        await bed.set(try bed.pullRequest(1, branch: "work-1"))
        try await bed.refresh()

        let later = try await GitHubBed(records: try await bed.store.load(), progress: progress)
        let days = 200.0
        later.clock.advance(by: days * 24 * 3600)
        await later.set(try later.pullRequest(1, branch: "work-1", state: .merged, minute: 60))
        try await later.refresh()
        #expect(try await later.links("WORK-1").map(\.state.known) == [.merged])
    }

    @Test func otherCommandsRunWhileGitHubIsSlow() async throws {
        let slow = SlowGitHub()
        let clock = FixedWallClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let commands = CommandLayer(
            store: InMemoryTrackerStore(), clock: clock, gitHub: GitHubReader(client: slow, clock: clock))
        _ = try await commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        _ = try await commands.execute(ConnectRepository(projectKey: "WORK", repository: "a/b"), as: .user)
        async let refresh = commands.execute(RefreshGitHub(), as: .user)
        await slow.waitUntilAsked()

        _ = try await commands.execute(CreateTask(title: "Meanwhile"), as: .user)

        await slow.answer()
        #expect(try await refresh.repositories.count == 1)
    }
}

actor Counter {
    private(set) var number = 0
    func add() { number += 1 }
}

/// Answers only when it is told to.
private actor SlowGitHub: GitHubClient {
    private let asked = AsyncStream<Void>.makeStream()
    private let answered = AsyncStream<Void>.makeStream()

    func waitUntilAsked() async { for await _ in asked.stream { return } }
    func answer() { answered.continuation.yield() }

    func repositoryID(
        of repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<Int> { .changed(1, validator: nil) }
    func pullRequests(
        in repository: GitHubRepository, updatedSince date: Date?, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubPullRequest]> {
        asked.continuation.yield()
        for await _ in answered.stream { break }
        return .changed([], validator: nil)
    }

    func pullRequest(
        _ number: Int, in repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<GitHubPullRequest> { .unchanged }
    func commits(
        in repository: GitHubRepository, on branch: String?, since date: Date?, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubCommit]> { .unchanged }
    func branches(
        in repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubBranch]> { .unchanged }
    func pullRequests(with sha: String, in repository: GitHubRepository) async throws -> [GitHubPullRequest] { [] }
    func issues(
        in repository: GitHubRepository, updatedSince date: Date?, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubIssue]> { .unchanged }
    func subIssues(
        of number: Int, in repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubIssue]> { .unchanged }
    func comments(
        on number: Int, in repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubComment]> { .unchanged }
}
