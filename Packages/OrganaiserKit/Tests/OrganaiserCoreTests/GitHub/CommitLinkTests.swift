import Foundation
@testable import OrganaiserCore
import Testing

/// Commits that name a Task after a magic word, where that is switched on.
struct CommitLinkTests {
    private func bed(linksCommits: Bool = true) async throws -> GitHubBed {
        let bed = try await GitHubBed()
        if linksCommits {
            _ = try await bed.commands.execute(
                SetCommitLinking(projectKey: "WORK", repository: "dk2la/organaiser", isOn: true), as: .user)
        }
        return bed
    }

    /// A commit made now.
    private func commit(_ sha: String, _ message: String, in bed: GitHubBed) throws -> GitHubCommit {
        bed.clock.advance(by: 60)
        return GitHubCommit(
            sha: sha, message: message,
            address: try #require(URL(string: "https://github.com/dk2la/organaiser/commit/\(sha)")),
            committedAt: bed.clock.now)
    }

    @Test func commitsAreNotReadUntilThatIsSwitchedOn() async throws {
        let bed = try await bed(linksCommits: false)
        await bed.gitHub.set(
            [try commit("aaaaaaaaaa", "Fixes WORK-1", in: bed)], on: nil, in: GitHubBed.repository)
        try await bed.poll()
        #expect(await bed.gitHub.requestCount == 2)
        #expect(try await bed.links("WORK-1").isEmpty)

        // What was committed before does not count.
        bed.clock.advance(by: 60)
        _ = try await bed.commands.execute(
            SetCommitLinking(projectKey: "WORK", repository: "dk2la/organaiser", isOn: true), as: .user)
        #expect(try await bed.log().first?.summary == "Switched on linking the commits of “dk2la/organaiser”")
        try await bed.poll()
        #expect(try await bed.links("WORK-1").isEmpty)
        #expect(try await bed.status("WORK-1") == "Backlog")
    }

    @Test func aCommitStartsTheTaskWhenPushedAndCompletesItOnTheDefaultBranch() async throws {
        let bed = try await bed()
        let fix = try commit("abcdef1234", "Fix the login\n\nFixes WORK-1, part of WORK-2, see WORK-3", in: bed)
        await bed.gitHub.set([fix], on: "login", in: GitHubBed.repository)
        try await bed.poll()
        let link = try #require(try await bed.links("WORK-1").first)
        #expect(link.kind.known == .commit)
        #expect(link.title == "Fix the login")
        #expect(link.number == nil)
        #expect(try await bed.links("WORK-3").isEmpty)
        for task in ["WORK-1", "WORK-2"] { #expect(try await bed.status(task) == "In Progress") }

        await bed.gitHub.set([fix], on: nil, in: GitHubBed.repository)
        try await bed.poll()
        #expect(try await bed.status("WORK-1") == "Done")
        #expect(try await bed.status("WORK-2") == "In Progress")
        #expect(try await bed.moves().contains {
            $0.summary == "Moved Task WORK-1 “One”, commit abcdef1 “Fix the login” reached the default branch"
        })
        // Applied once.
        try await bed.move("WORK-1", to: "To Do")
        try await bed.poll()
        let restarted = try await GitHubBed(records: try await bed.store.load())
        restarted.clock.advance(by: 3600)
        await restarted.gitHub.set([fix], on: nil, in: GitHubBed.repository)
        try await restarted.poll()
        for mac in [bed, restarted] { #expect(try await mac.status("WORK-1") == "To Do") }
    }

    @Test func aCommitStraightToTheDefaultBranchCompletesTheTask() async throws {
        let bed = try await bed()
        await bed.gitHub.set(
            [try commit("aaaaaaaaaa", "Closes WORK-1", in: bed), try commit("bbbbbbbbbb", "Part of WORK-2", in: bed)],
            on: nil, in: GitHubBed.repository)
        try await bed.poll()
        #expect(try await bed.status("WORK-1") == "Done")
        #expect(try await bed.status("WORK-2") == "In Progress")
    }

    /// Its message is written by whoever opened the pull request, although a collaborator merged it.
    @Test func aCommitFromAnOutsidersPullRequestMovesNothing() async throws {
        let bed = try await bed()
        await bed.gitHub.set(
            [try commit("aaaaaaaaaa", "Typo (#7)\n\nFixes WORK-1", in: bed)], on: nil, in: GitHubBed.repository)
        await bed.gitHub.set(pullRequests: [7], ofCommit: "aaaaaaaaaa", in: GitHubBed.repository)
        try await bed.poll(try bed.pullRequest(7, state: .merged, by: .other))
        #expect(try await bed.links("WORK-1").map(\.isByCollaborator) == [false])
        #expect(try await bed.status("WORK-1") == "Backlog")
    }

    @Test func aCommitOfALinkedPullRequestAddsNothing() async throws {
        let bed = try await bed()
        let fix = try commit("aaaaaaaaaa", "Fixes WORK-1", in: bed)
        await bed.gitHub.set([fix], on: "login", in: GitHubBed.repository)
        try await bed.poll()
        await bed.gitHub.set(pullRequests: [1], ofCommit: fix.sha, in: GitHubBed.repository)
        await bed.gitHub.set([fix], on: nil, in: GitHubBed.repository)
        try await bed.setRule(.merged, on: "develop", to: nil)
        // Its pull request went into a branch where merging means nothing, so the commit completes nothing either.
        try await bed.poll(try bed.pullRequest(1, title: "WORK-1", state: .merged))
        #expect(try await bed.status("WORK-1") == "In Progress")
        #expect(try await bed.links("WORK-1").count == 2)

        let second = try commit("bbbbbbbbbb", "Fixes WORK-2", in: bed)
        await bed.gitHub.set(pullRequests: [2], ofCommit: second.sha, in: GitHubBed.repository)
        await bed.gitHub.set([second], on: nil, in: GitHubBed.repository)
        try await bed.poll(try bed.pullRequest(2, title: "WORK-2"))
        #expect(try await bed.links("WORK-2").map(\.kind.known) == [.pullRequest])
    }

    /// The commits of a branch stay open after a squash, and are no pull requests.
    @Test func commitsDoNotCountInTheFilterForPullRequests() async throws {
        let bed = try await bed()
        await bed.gitHub.set(
            [try commit("aaaaaaaaaa", "Fixes WORK-1", in: bed), try commit("bbbbbbbbbb", "Fixes WORK-2", in: bed)],
            on: "login", in: GitHubBed.repository)
        try await bed.poll()
        try await bed.poll(try bed.pullRequest(1, branch: "work-1", state: .merged))
        #expect(try await bed.links("WORK-1").count == 2)
        let titles = { (condition: TaskCondition) in
            let query = ViewQuery(filter: TaskFilter(conditions: [condition]), closed: .all)
            return try await bed.commands.execute(ListTasks(query), as: .user).groups.flatMap(\.tasks).map(\.title)
        }
        #expect(try await titles(TaskCondition(.link, .includesAny, ["open"])).isEmpty)
        #expect(try await titles(TaskCondition(.link, .includesAny, ["merged"])) == ["One"])
        #expect(try await Set(titles(TaskCondition(.link, .hasNone))) == ["Two", "Three"])
    }

    /// GitHub may not know yet which pull request a commit came with. Its message says that there is one.
    @Test func aCommitThatNamesItsPullRequestWaitsUntilGitHubKnowsIt() async throws {
        let bed = try await bed()
        await bed.gitHub.set(
            [try commit("aaaaaaaaaa", "Typo (#7)\n\nFixes WORK-1", in: bed)], on: nil, in: GitHubBed.repository)
        try await bed.poll()
        #expect(try await bed.links("WORK-1").isEmpty)
        await bed.gitHub.set(pullRequests: [7], ofCommit: "aaaaaaaaaa", in: GitHubBed.repository)
        try await bed.poll(try bed.pullRequest(7, state: .merged, by: .other))
        #expect(try await bed.links("WORK-1").map(\.isByCollaborator) == [false])
        #expect(try await bed.status("WORK-1") == "Backlog")

        // The number of something else holds it up only for a while.
        await bed.gitHub.set(
            [try commit("bbbbbbbbbb", "Fixes WORK-2, see (#99)", in: bed)], on: nil, in: GitHubBed.repository)
        try await bed.poll()
        #expect(try await bed.status("WORK-2") == "Backlog")
        bed.clock.advance(by: 600)
        try await bed.poll()
        #expect(try await bed.status("WORK-2") == "Done")
    }

    /// After a squash the commit itself never gets to the default branch.
    @Test func aCommitElsewhereHoldsNothingUpAndAnOpenPullRequestHoldsUpACommit() async throws {
        let bed = try await bed()
        await bed.gitHub.set(
            [try commit("aaaaaaaaaa", "Fixes WORK-1", in: bed)], on: "login", in: GitHubBed.repository)
        try await bed.poll()
        try await bed.poll(try bed.pullRequest(1, branch: "work-1", state: .merged))
        #expect(try await bed.status("WORK-1") == "Done")

        try await bed.poll(try bed.pullRequest(2, body: "Part of WORK-2"))
        await bed.gitHub.set(
            [try commit("bbbbbbbbbb", "Fixes WORK-2", in: bed)], on: nil, in: GitHubBed.repository)
        try await bed.poll()
        #expect(try await bed.status("WORK-2") == "In Progress")
        try await bed.poll(try bed.pullRequest(2, body: "Part of WORK-2", state: .merged))
        #expect(try await bed.status("WORK-2") == "Done")
    }

    @Test func onlyBranchesThatMovedAreRead() async throws {
        let bed = try await bed()
        for branch in ["a", "b"] {
            await bed.gitHub.set([try commit("\(branch)1", "Work", in: bed)], on: branch, in: GitHubBed.repository)
        }
        try await bed.poll()
        // The repository, pull requests, the default branch, the list of branches and both branches.
        #expect(await bed.gitHub.requestCount == 6)
        await bed.gitHub.set([try commit("a2", "Work", in: bed)], on: "a", in: GitHubBed.repository)
        try await bed.poll()
        #expect(await bed.gitHub.requestCount == 11)
    }

    @Test func aTokenThatMayNotReadCommitsIsReported() async throws {
        let bed = try await bed()
        let reader = GitHubWorkReader(client: RefusingCommits(), clock: bed.clock)
        let request = GitHubWorkRequest(repository: GitHubBed.repository, commitsSince: bed.clock.now)
        _ = await reader.read([request], isAsked: false) { _ in true }
        #expect(await reader.problem(of: GitHubBed.repository) != nil)
    }
}

/// Nothing but the branches can be read.
private struct RefusingCommits: GitHubClient {
    func repositoryID(
        of repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<Int> { .changed(1, validator: nil) }
    func pullRequests(
        in repository: GitHubRepository, updatedSince date: Date?, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubPullRequest]> { .unchanged }
    func pullRequest(
        _ number: Int, in repository: GitHubRepository, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<GitHubPullRequest> { .unchanged }
    func commits(
        in repository: GitHubRepository, on branch: String?, since date: Date?, validator: GitHubValidator?
    ) async throws -> GitHubAnswer<[GitHubCommit]> { throw GitHubError.unreachable }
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
