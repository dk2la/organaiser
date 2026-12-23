import Foundation
import OrganaiserCore
import Testing

/// The GitHub adapter with canned HTTP answers; no network.
struct GitHubRESTClientTests {
    private let repository = GitHubRepository(owner: "dk2la", name: "organaiser")
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let http = CannedHTTP()

    private var client: GitHubRESTClient {
        GitHubRESTClient(transport: http, clock: FixedWallClock(now: now)) { GitHubToken("github_pat_secret") }
    }

    // MARK: Requests

    @Test func aRequestCarriesTheTokenAndTheAPIVersionAndOnlyReads() async throws {
        await http.reply(json: "[]")

        _ = try await client.pullRequests(in: repository, updatedSince: nil, validator: nil)

        let request = try #require(await http.requests.first)
        #expect(request.httpMethod == "GET")
        #expect(request.httpBody == nil)
        #expect(request.url?.absoluteString == "https://api.github.com/repos/dk2la/organaiser/pulls"
            + "?state=all&sort=updated&direction=desc&per_page=100")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer github_pat_secret")
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/vnd.github+json")
        #expect(request.value(forHTTPHeaderField: "X-GitHub-Api-Version") == "2026-03-10")
        #expect(request.value(forHTTPHeaderField: "User-Agent") == "Organaiser")
        #expect(request.value(forHTTPHeaderField: "If-None-Match") == nil)
        #expect(request.cachePolicy == .reloadIgnoringLocalCacheData)
    }

    @Test func everyRequestReadsItsOwnAddress() async throws {
        await http.replyToAll(json: "[]")
        _ = try await client.commits(in: repository, on: nil, since: nil, validator: nil)
        _ = try await client.commits(in: repository, on: "feature/a&b+c", since: nil, validator: nil)
        _ = try await client.issues(in: repository, updatedSince: nil, validator: nil)
        _ = try await client.subIssues(of: 7, in: repository, validator: nil)
        _ = try await client.comments(on: 7, in: repository, validator: nil)
        _ = try await client.branches(in: repository, validator: nil)
        _ = try await client.pullRequests(with: "abc123", in: repository)

        #expect(await http.requests.map { $0.url?.absoluteString ?? "" } == [
            "commits?per_page=100",
            "commits?sha=feature%2Fa%26b%2Bc&per_page=100",
            "issues?state=all&sort=updated&direction=desc&per_page=100",
            "issues/7/sub_issues?per_page=100",
            "issues/7/comments?per_page=100",
            "branches?per_page=100",
            "commits/abc123/pulls?per_page=100"
        ].map { "https://api.github.com/repos/dk2la/organaiser/" + $0 })
        #expect(await http.requests.allSatisfy { $0.httpMethod == "GET" && $0.httpBody == nil })
    }

    @Test func branchesAreReadWithTheCommitTheyAreAt() async throws {
        await http.reply(json: #"[{"name": "main", "commit": {"sha": "abc", "url": "x"}, "protected": true}]"#)
        guard case .changed(let branches, _) = try await client.branches(in: repository, validator: nil)
        else { return #expect(Bool(false), "Nothing was read") }
        #expect(branches == [GitHubBranch(name: "main", sha: "abc")])
    }

    @Test func withoutATokenThereIsNoRequest() async {
        for token in [nil, GitHubToken("")] {
            let client = GitHubRESTClient(transport: http) { token }
            await #expect(throws: GitHubError.missingToken) {
                try await client.pullRequests(in: repository, updatedSince: nil, validator: nil)
            }
        }
        #expect(await http.requests.isEmpty)
    }

    // MARK: Answers

    @Test func pullRequestsAreReadWithTheirState() async throws {
        await http.reply(json: "[" + [
            Canned.pullRequest(number: 4, extra: #""requested_teams": [{"id": 1}]"#),
            Canned.pullRequest(number: 3, extra: #""draft": true, "requested_reviewers": [], "body": null"#),
            Canned.pullRequest(number: 2, state: "closed", extra: #""merged_at": "2027-01-10T10:00:00Z""#),
            Canned.pullRequest(number: 1, state: "closed", extra: #""requested_reviewers": [{"id": 5}]"#)
        ].joined(separator: ",") + "]")

        let found = try await client.pullRequests(in: repository, updatedSince: nil, validator: nil).value

        let first = try #require(found?.first)
        #expect(first == GitHubPullRequest(
            id: 1004, number: 4, title: "Pull request 4", body: "Fixes ORG-4",
            address: try #require(URL(string: "https://github.com/dk2la/organaiser/pull/4")),
            branch: "feature/org-4", targetBranch: "develop", state: .open, isReviewRequested: true,
            createdAt: try date("2027-01-01T10:00:00Z"), updatedAt: try date("2027-01-10T10:00:00Z")))
        #expect(found?.map(\.state) == [.open, .open, .merged, .closed])
        #expect(found?.map(\.isDraft) == [false, true, false, false])
        #expect(found?.map(\.isReviewRequested) == [true, false, false, true])
        #expect(found?[1].body == "")
        #expect(found?[2].mergedAt == (try date("2027-01-10T10:00:00Z")))
    }

    @Test(arguments: [
        ("clean", GitHubMergeState.clean, true), ("has_hooks", .hasHooks, true),
        ("unstable", .unstable, false), ("behind", .behind, false), ("blocked", .blocked, false),
        ("dirty", .dirty, false), ("draft", .draft, false), ("unknown", .unknown, false),
        ("added_later", .unknown, false)
    ])
    func aSinglePullRequestHasItsMergeState(raw: String, state: GitHubMergeState, isReady: Bool) async throws {
        await http.reply(json: Canned.pullRequest(number: 4, extra: #""mergeable_state": "\#(raw)""#))

        let found = try await client.pullRequest(4, in: repository, validator: nil).value

        #expect(found?.mergeState == state)
        #expect(found?.mergeState?.isReadyForMerge == isReady)
        #expect(await http.requests.first?.url?.path == "/repos/dk2la/organaiser/pulls/4")
    }

    @Test func commitsAreRead() async throws {
        await http.reply(json: "[" + Canned.commit("abc", at: "2027-01-10T10:00:00Z") + "]")

        let found = try await client.commits(in: repository, on: nil, since: nil, validator: nil).value

        #expect(found == [GitHubCommit(
            sha: "abc", message: "Fixes ORG-1",
            address: try #require(URL(string: "https://github.com/dk2la/organaiser/commit/abc")),
            committedAt: try date("2027-01-10T10:00:00Z"))])
    }

    @Test func issuesAreReadWithoutPullRequests() async throws {
        await http.reply(json: "[" + [
            Canned.issue(number: 5, extra: #"""
                "labels": ["bug", {"name": "ui", "color": "ff0000"}, {"id": 3}],
                "sub_issues_summary": {"total": 2, "completed": 1, "percent_completed": 50}, "comments": 3
                """#),
            Canned.issue(number: 4, extra: #""pull_request": {"url": "https://api.github.com/x"}"#),
            Canned.issue(number: 3, state: "closed", extra: #""state_reason": "completed""#),
            Canned.issue(number: 2, state: "closed", extra: #""state_reason": "duplicate""#),
            Canned.issue(number: 1, state: "closed", extra: #""state_reason": null, "body": null"#)
        ].joined(separator: ",") + "]")

        let found = try await client.issues(in: repository, updatedSince: nil, validator: nil).value

        #expect(found?.first == GitHubIssue(
            id: 2005, number: 5, title: "Issue 5", body: "Text",
            address: try #require(URL(string: "https://github.com/dk2la/organaiser/issues/5")),
            labels: [GitHubLabel(name: "bug"), GitHubLabel(name: "ui", color: "ff0000")],
            subIssueCount: 2, commentCount: 3,
            createdAt: try date("2027-01-01T10:00:00Z"), updatedAt: try date("2027-01-10T10:00:00Z")))
        #expect(found?.map(\.number) == [5, 3, 2, 1])
        #expect(found?.map(\.state) == [.open, .completed, .notPlanned, .completed])
    }

    @Test func anIssueSaysWhereItsParentIsAndWhenItWasClosed() async throws {
        await http.reply(json: "[" + [
            Canned.issue(number: 2, state: "closed", extra: #"""
                "parent_issue_url": "https://api.github.com/repos/Acme/site/issues/7",
                "closed_at": "2027-01-09T10:00:00Z"
                """#),
            Canned.issue(number: 1, extra: #""closed_at": null"#)
        ].joined(separator: ",") + "]")

        let found = try await client.issues(in: repository, updatedSince: nil, validator: nil).value

        #expect(found?.map(\.parent?.description) == ["Acme/site#7", nil])
        #expect(found?.map(\.closedAt) == [try date("2027-01-09T10:00:00Z"), nil])
    }

    @Test func openIssuesAreReadHoweverOldWithoutPullRequests() async throws {
        await http.reply(json: "[" + [
            Canned.issue(number: 2, extra: #""pull_request": {"url": "https://api.github.com/x"}"#),
            Canned.issue(number: 1, updated: "2001-01-10T10:00:00Z")
        ].joined(separator: ",") + "]")

        #expect(try await client.openIssues(in: repository).map(\.number) == [1])
        #expect(await http.requests.first?.url?.query()?.contains("state=open") == true)
    }

    @Test func subIssuesAndCommentsAreRead() async throws {
        await http.reply(json: "[" + Canned.issue(number: 9) + "]")
        await http.reply(json: """
            [{"id": 1, "body": "Hi", "user": {"login": "dk2la"}, "html_url": "https://github.com/c/1",
              "created_at": "2027-01-01T10:00:00Z", "updated_at": "2027-01-10T10:00:00Z"},
             {"id": 2, "body": null, "user": null, "html_url": "https://github.com/c/2",
              "created_at": "2027-01-01T10:00:00Z", "updated_at": "2027-01-10T10:00:00Z"}]
            """)

        let subIssues = try await client.subIssues(of: 5, in: repository, validator: nil).value
        let comments = try await client.comments(on: 5, in: repository, validator: nil).value

        #expect(subIssues?.map(\.id) == [2009])
        #expect(comments?.map(\.body) == ["Hi", ""])
        #expect(comments?.map(\.author) == ["dk2la", nil])
        #expect(comments?.first?.updatedAt == (try date("2027-01-10T10:00:00Z")))
    }

    @Test(arguments: ["{}", "not json", #"[{"number": 1}]"#])
    func anAnswerThatCannotBeReadIsAnError(body: String) async {
        await http.reply(json: body)

        await expect(.invalidResponse)
    }

    // MARK: Pages

    @Test func furtherPagesAreFollowedByTheirLink() async throws {
        let next = "https://api.github.com/repositories/42/pulls?per_page=100&page=2"
        await http.reply(
            headers: ["Link": "<https://api.github.com/x?page=9>; rel=\"last\", <\(next)>; rel=\"next\""],
            json: "[\(Canned.pullRequest(number: 3)), \(Canned.pullRequest(number: 2))]")
        // Number 2 moved to this page because another one was updated in between.
        await http.reply(
            headers: ["Link": "<https://api.github.com/x?page=1>; rel=\"prev\""],
            json: "[\(Canned.pullRequest(number: 2)), \(Canned.pullRequest(number: 1))]")

        let found = try await client.pullRequests(in: repository, updatedSince: nil, validator: nil).value

        #expect(found?.map(\.number) == [3, 2, 1])
        #expect(await http.requests.map { $0.url?.absoluteString }.last == next)
        #expect(await http.requests.last?.value(forHTTPHeaderField: "Authorization") == "Bearer github_pat_secret")
    }

    @Test func readingStopsAtTheFirstItemThatIsTooOld() async throws {
        await http.reply(headers: ["Link": Canned.nextLink], json: "[" + [
            Canned.issue(number: 3, updated: "2027-01-10T10:00:00Z"),
            Canned.issue(number: 2, updated: "2027-01-09T10:00:00Z"),
            Canned.issue(number: 1, updated: "2027-01-08T10:00:00Z")
        ].joined(separator: ",") + "]")

        let found = try await client.issues(
            in: repository, updatedSince: try date("2027-01-09T10:00:00Z"), validator: nil).value

        #expect(found?.map(\.number) == [3, 2])
        #expect(await http.requests.count == 1)
    }

    /// Commits follow the history, so an older one can come before a newer one.
    @Test func commitsAreReadUntilAWholePageIsTooOld() async throws {
        await http.reply(headers: ["Link": Canned.nextLink], json: "[" + [
            Canned.commit("new", at: "2027-01-10T10:00:00Z"), Canned.commit("old", at: "2027-01-01T10:00:00Z")
        ].joined(separator: ",") + "]")
        let third = "<https://api.github.com/repositories/42/next?page=3>; rel=\"next\""
        await http.reply(headers: ["Link": third], json: "[" + [
            Canned.commit("late", at: "2027-01-09T10:00:00Z"), Canned.commit("old2", at: "2027-01-01T10:00:00Z")
        ].joined(separator: ",") + "]")
        await http.reply(
            headers: ["Link": Canned.nextLink], json: "[" + Canned.commit("old3", at: "2027-01-01T10:00:00Z") + "]")

        let found = try await client.commits(
            in: repository, on: nil, since: try date("2027-01-05T10:00:00Z"), validator: nil).value

        #expect(found?.map(\.sha) == ["new", "late"])
        #expect(await http.requests.count == 3)
    }

    @Test func aLinkInCirclesIsAnError() async {
        await http.replyToAll(headers: ["Link": Canned.nextLink], json: "[]")

        await expect(.invalidResponse)
        #expect(await http.requests.count == 2)
    }

    // MARK: Unchanged answers

    @Test func anUnchangedAnswerIsRecognizedByItsValidator() async throws {
        await http.reply(headers: ["ETag": "W/\"abc\""], json: "[]")
        await http.reply(status: 304)

        let first = try await client.pullRequests(in: repository, updatedSince: nil, validator: nil)
        let second = try await client.pullRequests(
            in: repository, updatedSince: now, validator: GitHubValidator(rawValue: "W/\"abc\""))

        #expect(first == .changed([], validator: GitHubValidator(rawValue: "W/\"abc\"")))
        #expect(second == .unchanged)
        let requests = await http.requests
        #expect(requests.last?.value(forHTTPHeaderField: "If-None-Match") == "W/\"abc\"")
        #expect(requests.last?.url == requests.first?.url, "the date must not change the address")
    }

    /// The latest updates are on the first page, so its validator covers the whole list.
    @Test func theValidatorOfAListByUpdateIsThatOfItsFirstPage() async throws {
        await http.reply(headers: ["ETag": "\"one\"", "Link": Canned.nextLink], json: "[]")
        await http.reply(headers: ["ETag": "\"two\""], json: "[]")

        let answer = try await client.issues(
            in: repository, updatedSince: nil, validator: GitHubValidator(rawValue: "\"zero\""))

        #expect(answer == .changed([], validator: GitHubValidator(rawValue: "\"one\"")))
        #expect(await http.requests.map { $0.value(forHTTPHeaderField: "If-None-Match") } == ["\"zero\"", nil])
    }

    /// A new comment is on the last page, which the first page's validator says nothing about.
    @Test func commentsOnSeveralPagesHaveNoValidator() async throws {
        await http.reply(headers: ["ETag": "\"one\"", "Link": Canned.nextLink], json: "[]")
        await http.reply(headers: ["ETag": "\"two\""], json: "[]")
        await http.reply(headers: ["ETag": "\"only\""], json: "[]")

        let long = try await client.comments(on: 5, in: repository, validator: nil)
        let short = try await client.comments(on: 5, in: repository, validator: nil)

        #expect(long == .changed([], validator: nil))
        #expect(short == .changed([], validator: GitHubValidator(rawValue: "\"only\"")))
    }

    // MARK: Support

    private func expect(_ error: GitHubError, sourceLocation: SourceLocation = #_sourceLocation) async {
        await #expect(throws: error, sourceLocation: sourceLocation) {
            try await client.pullRequests(in: repository, updatedSince: nil, validator: nil)
        }
    }

    private func date(_ text: String) throws -> Date {
        try Date(text, strategy: .iso8601)
    }
}
