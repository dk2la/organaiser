import Foundation
import OrganaiserCore
import Testing

/// The fake answers the way the adapter does, so that tests built on it mean something.
struct FakeGitHubClientTests {
    private let repository = GitHubRepository(owner: "dk2la", name: "organaiser")
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func itAnswersWithTheLatestUpdateFirstFromTheDateAskedFor() async throws {
        let gitHub = FakeGitHubClient()
        await gitHub.set([try pullRequest(1, updatedAt: start), try pullRequest(2, updatedAt: start + 10),
                          try pullRequest(3, updatedAt: start + 5)], in: repository)

        let all = try await gitHub.pullRequests(in: repository, updatedSince: nil, validator: nil).value
        let recent = try await gitHub.pullRequests(in: repository, updatedSince: start + 5, validator: nil).value

        #expect(all?.map(\.number) == [2, 3, 1])
        #expect(recent?.map(\.number) == [2, 3])
    }

    @Test func itAnswersUnchangedUntilSomethingChanges() async throws {
        let gitHub = FakeGitHubClient()
        await gitHub.set([try issue(1)], in: repository)
        let first = try await gitHub.issues(in: repository, updatedSince: nil, validator: nil)
        guard case .changed(_, let validator?) = first else {
            Issue.record("no validator")
            return
        }

        #expect(try await gitHub.issues(in: repository, updatedSince: nil, validator: validator) == .unchanged)
        await gitHub.set([try issue(1), try issue(2)], in: repository)
        let changed = try await gitHub.issues(in: repository, updatedSince: nil, validator: validator).value
        #expect(changed?.count == 2)
    }

    @Test func onlyASinglePullRequestHasItsMergeState() async throws {
        let gitHub = FakeGitHubClient()
        var ready = try pullRequest(1, updatedAt: start)
        ready.mergeState = .clean
        await gitHub.set([ready], in: repository)

        let listed = try await gitHub.pullRequests(in: repository, updatedSince: nil, validator: nil).value
        let single = try await gitHub.pullRequest(1, in: repository, validator: nil).value

        #expect(listed?.first?.mergeState == nil)
        #expect(single?.mergeState == .clean)
        await #expect(throws: GitHubError.itemNotFound(repository, number: 9)) {
            try await gitHub.pullRequest(9, in: repository, validator: nil)
        }
    }

    @Test func commitsSubIssuesAndCommentsBelongToTheirBranchOrIssue() async throws {
        let gitHub = FakeGitHubClient()
        let address = try #require(URL(string: "https://github.com/x"))
        await gitHub.set([GitHubCommit(sha: "a", message: "", address: address, committedAt: start)],
                         on: nil, in: repository)
        await gitHub.set([try issue(2)], asSubIssuesOf: 1, in: repository)
        await gitHub.set(
            [GitHubComment(id: 1, body: "Hi", author: nil, address: address, createdAt: start, updatedAt: start)],
            on: 1, in: repository)

        #expect(try await gitHub.commits(in: repository, on: nil, since: start, validator: nil).value?.count == 1)
        #expect(try await gitHub.commits(in: repository, on: nil, since: start + 1, validator: nil).value == [])
        #expect(try await gitHub.commits(in: repository, on: "other", since: nil, validator: nil).value == [])
        #expect(try await gitHub.subIssues(of: 1, in: repository, validator: nil).value?.map(\.number) == [2])
        #expect(try await gitHub.comments(on: 1, in: repository, validator: nil).value?.map(\.body) == ["Hi"])
        #expect(try await gitHub.comments(on: 2, in: repository, validator: nil).value == [])
    }

    @Test func itFailsWhenToldToAndForAnUnknownRepository() async throws {
        let gitHub = FakeGitHubClient()
        await #expect(throws: GitHubError.repositoryNotFound(repository)) {
            try await gitHub.issues(in: repository, updatedSince: nil, validator: nil)
        }
        await gitHub.set([try issue(1)], in: repository)

        await gitHub.fail(with: .tokenRejected)
        for _ in 1...2 {
            await #expect(throws: GitHubError.tokenRejected) {
                try await gitHub.issues(in: repository, updatedSince: nil, validator: nil)
            }
        }
        await gitHub.fail(with: nil)

        #expect(try await gitHub.issues(in: repository, updatedSince: nil, validator: nil).value?.count == 1)
        #expect(await gitHub.requestCount == 4)
    }

    private func pullRequest(_ number: Int, updatedAt: Date) throws -> GitHubPullRequest {
        GitHubPullRequest(
            id: number, number: number, title: "", address: try #require(URL(string: "https://github.com/p")),
            branch: "a", targetBranch: "b", createdAt: start, updatedAt: updatedAt)
    }

    private func issue(_ number: Int) throws -> GitHubIssue {
        GitHubIssue(
            id: number, number: number, title: "", address: try #require(URL(string: "https://github.com/i")),
            createdAt: start, updatedAt: start)
    }
}
