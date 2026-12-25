import Foundation
@testable import OrganaiserCore
import Testing

/// How much GitHub is asked, and what one problem holds up.
struct GitHubLoadTests {
    private static let site = GitHubRepository(owner: "dk2la", name: "site")

    /// So many pull requests that wait to be ready for merge, where a rule asks for that.
    private func waiting(_ count: Int) async throws -> GitHubBed {
        let bed = try await GitHubBed()
        _ = try await bed.addStatus("Ready")
        try await bed.setRule(.readyForMerge, to: "Ready")
        await bed.gitHub.set(try (1...count).map { number in
            var pullRequest = try bed.pullRequest(number, branch: "work-1", minute: 1)
            pullRequest.mergeState = .clean
            return pullRequest
        }, in: GitHubBed.repository)
        return bed
    }

    @Test func everyWaitingPullRequestGetsItsTurn() async throws {
        let bed = try await waiting(25)
        // Linked in the first round, asked about in the next ones.
        for _ in 0..<3 { try await bed.poll() }
        #expect(try await bed.links("WORK-1").allSatisfy { $0.state.known == .readyForMerge })
        #expect(try await bed.status("WORK-1") == "Ready")
    }

    @Test func aPullRequestThatIsGoneHoldsUpNoOther() async throws {
        let bed = try await waiting(3)
        await bed.gitHub.fail(.pullRequest(3), with: .itemNotFound(GitHubBed.repository, number: 3))
        for _ in 0..<2 { try await bed.poll() }
        let ready = try await bed.links("WORK-1").filter { $0.state.known == .readyForMerge }
        #expect(ready.compactMap(\.number).sorted() == [1, 2])
        #expect(try await bed.refresh().repositories.first?.problem == nil)
    }

    /// GitHub may say "unchanged" although the checks ended, so now and then the whole answer is asked for.
    @Test func whetherItIsReadyIsAskedConditionallyAndSometimesAnew() async throws {
        let client = CountingReadiness(), clock = FixedWallClock(now: GitHubBed.start)
        let reader = GitHubWorkReader(client: client, clock: clock)
        let request = GitHubWorkRequest(repository: GitHubBed.repository, pullRequests: ["1001": 1])
        for _ in 0..<20 {
            let work = await reader.read([request], isAsked: false) { _ in true }
            #expect(work.isReady == ["1001": true])
            clock.advance(by: 60)
        }
        #expect(await client.conditional == 18)
        #expect(await client.anew == 2)
    }

    @Test func manyBusyRepositoriesStayWellBelowGitHubsLimit() async throws {
        let bed = try await GitHubBed()
        let names = (1...30).map { GitHubRepository(owner: "dk2la", name: "r\($0)") }
        for name in names {
            await bed.gitHub.set([GitHubPullRequest](), in: name)
            try await bed.run(ConnectRepository(projectKey: "WORK", repository: name.description))
        }
        let poller = GitHubPoller(commands: bed.commands, clock: bed.clock) {}
        for minute in 0..<60 {
            // Something changes everywhere all the time, so that no answer is free.
            for name in names {
                await bed.gitHub.set(
                    [try bed.pullRequest(1, title: "\(minute)", minute: Double(minute))], in: name)
            }
            await poller.poll(after: bed.clock.now)
            bed.clock.advance(by: 60)
        }
        #expect(await bed.gitHub.requestCount < 2_200, "in an hour")
        // Each one is read again and again.
        let last = bed.clock.now
        #expect(await bed.reader.status(of: try await bed.commands.execute(ListRepositories(), as: .user))
            .allSatisfy { $0.readAt.map { last.timeIntervalSince($0) < 600 } ?? false })
    }

    /// It is no update for GitHub, so the list of what changed lately does not show it.
    @Test func aNewParentOfAnOlderIssueIsNoticedWithinADay() async throws {
        let bed = try await GitHubBed.withIssues()
        let parent = try bed.issue(9, "Parent", made: 5, minute: 5)
        await bed.set(try bed.issue(7, "Child", state: .completed), parent)
        try await bed.sync()
        bed.clock.advance(by: 100 * 24 * 3600)
        let recent = try bed.issue(10, "Recent", made: 140_000, minute: 140_000)
        await bed.set(try bed.issue(7, "Child", state: .completed), parent, recent)
        try await bed.sync()

        let place = GitHubIssuePlace(GitHubBed.repository, number: 9)
        await bed.set(try bed.issue(7, "Child", state: .completed, parent: place), parent, recent)
        bed.clock.advance(by: 24 * 3600)
        try await bed.sync()

        #expect(try await bed.details("WORK-4").parent?.title == "Parent")
        // Not every minute.
        let requests = await bed.gitHub.requests.count { $0 == .issues }
        try await bed.sync()
        #expect(await bed.gitHub.requests.count { $0 == .issues } == requests + 1)
    }

    // MARK: Problems

    @Test func aRateLimitStopsAllThatUseTheToken() async throws {
        let bed = try await GitHubBed.withIssues()
        _ = try await bed.commands.execute(ConnectRepository(projectKey: "WORK", repository: "dk2la/site"), as: .user)
        await bed.gitHub.set([GitHubPullRequest](), in: Self.site)
        for name in ["dk2la/organaiser", "dk2la/site"] {
            _ = try await bed.commands.execute(
                SetCommitLinking(projectKey: "WORK", repository: name, isOn: true), as: .user)
        }
        // The last thing that is read of the first repository.
        await bed.gitHub.fail(.commits, with: .rateLimited(.secondary, retryAt: bed.clock.now + 1_800))
        try await bed.refresh()
        let requests = await bed.gitHub.requestCount
        #expect(await bed.gitHub.requests.last == .commits)
        #expect(await bed.gitHub.requests.count { $0 == .commits } == 1)

        for _ in 0..<5 {
            try await bed.refresh()
            try await bed.sync()
        }

        #expect(await bed.gitHub.requestCount == requests)
        let statuses = try await bed.refresh().repositories
        #expect(statuses.allSatisfy { $0.problem?.contains("rate limiting") == true })
        await bed.gitHub.fail(.commits, with: nil)
        bed.clock.advance(by: 1_800)
        #expect(try await bed.refresh().repositories.allSatisfy { $0.problem == nil })
    }

    @Test func pullRequestsAreReadAlsoWhenIssuesCannotBe() async throws {
        let bed = try await GitHubBed.withIssues()
        _ = try await bed.commands.execute(
            SetCommitLinking(projectKey: "WORK", repository: "dk2la/organaiser", isOn: true), as: .user)
        await bed.gitHub.fail(.issues, with: .insufficientAccess(permissions: "issues=read", message: nil))
        let poller = GitHubPoller(commands: bed.commands, clock: bed.clock) {}
        for _ in 0..<5 {
            await poller.poll(after: bed.clock.now)
            bed.clock.advance(by: 60)
        }
        let requests = await bed.gitHub.requests
        #expect(requests.count { $0 == .pullRequests } == 5)
        #expect(requests.count { $0 == .commits } == 5)
        #expect(requests.count { $0 == .issues } == 1)
        let status = await bed.reader.status(of: try await bed.commands.execute(ListRepositories(), as: .user)).first
        #expect(status?.problem?.contains("issues=read") == true)
        #expect(status?.needsToken == true)
    }

    /// More of its issues wait for their Comments than one run reads.
    @Test(arguments: [nil, FakeGitHubClient.Request.comments])
    func aRepositoryThatFailsDoesNotHoldUpTheIssuesOfOthers(request: FakeGitHubClient.Request?) async throws {
        let bed = try await GitHubBed.withIssues()
        await bed.set(try (1...70).map { try bed.issue($0, comments: 1) })
        #expect(try await bed.sync().newTasks == 30)
        try await bed.run(CreateProject(name: "Site", key: "SITE"))
        try await bed.run(ConnectRepository(projectKey: "SITE", repository: Self.site.description))
        try await bed.switchIssues(true, project: "SITE", repository: Self.site.description)
        await bed.set([try bed.issue(1, "Theirs", comments: 1, made: 60, minute: 60, repository: Self.site)],
                      in: Self.site)
        await bed.gitHub.fail(request, in: GitHubBed.repository, with: .http(status: 500, message: nil))

        let sync = try await bed.sync()

        #expect(sync.newTasks == 1)
        #expect(try await bed.details("SITE-1").task.title == "Theirs")
        #expect(!sync.hasMore)
        await bed.gitHub.fail(request, in: GitHubBed.repository, with: nil)
        #expect(try await bed.sync().newTasks == 30)
    }

    @Test(arguments: [FakeGitHubClient.Request.issues, .comments])
    func issuesThatKeepFailingAreTriedLessAndLessOften(request: FakeGitHubClient.Request) async throws {
        let bed = try await GitHubBed.withIssues()
        await bed.set(try bed.issue(7, comments: 1))
        await bed.gitHub.fail(request, with: .http(status: 500, message: nil))
        let poller = GitHubPoller(commands: bed.commands, clock: bed.clock) {}
        for _ in 0..<14 {
            await poller.poll(after: bed.clock.now)
            bed.clock.advance(by: 60)
        }
        // After 0, 2 and 6 minutes; the next one after 14.
        #expect(await bed.gitHub.requests.count { $0 == request } == 3)
        await bed.gitHub.fail(request, with: nil)
        try await bed.sync()
        #expect(try await bed.taken() == ["WORK-4 Bug"])
        #expect(try await bed.refresh().repositories.first?.problem == nil)
    }
}

/// One pull request that is ready and never changes.
private actor CountingReadiness: GitHubClient {
    private(set) var conditional = 0
    private(set) var anew = 0

    func pullRequest(
        _ number: Int, in repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<GitHubPullRequest> {
        guard validator == nil else {
            conditional += 1
            return .unchanged
        }
        anew += 1
        guard let address = URL(string: "https://github.com/dk2la/organaiser/pull/1") else { return .unchanged }
        return .changed(
            GitHubPullRequest(
                id: 1_001, number: 1, title: "", address: address, branch: "a", targetBranch: "b", mergeState: .clean,
                createdAt: GitHubBed.start, updatedAt: GitHubBed.start),
            validator: GitHubValidator(rawValue: "1"))
    }

    func repositoryID(
        of repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<Int> { .unchanged }
    func pullRequests(
        in repository: GitHubRepository, updatedSince date: Date?, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubPullRequest]> { .unchanged }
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
