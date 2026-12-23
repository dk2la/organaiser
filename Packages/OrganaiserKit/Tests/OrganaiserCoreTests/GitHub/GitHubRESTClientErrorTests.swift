import Foundation
import OrganaiserCore
import Testing

/// How the GitHub adapter reports failures, and where the token may go; no network.
struct GitHubRESTClientErrorTests {
    private let repository = GitHubRepository(owner: "dk2la", name: "organaiser")
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let http = CannedHTTP()

    private var client: GitHubRESTClient {
        GitHubRESTClient(transport: http, clock: FixedWallClock(now: now)) { GitHubToken("github_pat_secret") }
    }

    @Test func aSpentHourlyLimitSaysWhenItResets() async {
        for status in [403, 429] {
            await http.reply(
                status: status, headers: ["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": "1800001200"],
                json: #"{"message": "API rate limit exceeded for user ID 1."}"#)

            await expect(.rateLimited(.primary, retryAt: now + 1200))
        }
    }

    @Test func aRepositoryWithoutACommitHasNone() async throws {
        await http.reply(status: 409, json: #"{"message": "Git Repository is empty."}"#)
        let answer = try await client.commits(in: repository, on: nil, since: nil, validator: nil)
        #expect(answer == .changed([], validator: nil))
    }

    @Test func aSecondaryLimitSaysHowLongToWait() async {
        let message = #"{"message": "You have exceeded a secondary rate limit. Please wait a few minutes."}"#
        await http.reply(status: 403, headers: ["Retry-After": "90", "X-RateLimit-Remaining": "4000"], json: message)
        await expect(.rateLimited(.secondary, retryAt: now + 90))

        await http.reply(
            status: 429, headers: ["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": "1800000300"], json: message)
        await expect(.rateLimited(.secondary, retryAt: now + 300))

        await http.reply(status: 403, headers: ["X-RateLimit-Remaining": "4000"], json: message)
        await expect(.rateLimited(.secondary, retryAt: now + 60))

        await http.reply(status: 429, json: "")
        await expect(.rateLimited(.secondary, retryAt: now + 60))
    }

    @Test func aLimitInTheMiddleOfAListFailsTheWholeRead() async {
        await http.reply(headers: ["Link": Canned.nextLink, "ETag": "\"one\""], json: "[]")
        await http.reply(status: 429, headers: ["Retry-After": "30"])

        await expect(.rateLimited(.secondary, retryAt: now + 30))
    }

    @Test func anExpiredTokenIsRejected() async {
        await http.reply(status: 401, json: #"{"message": "Bad credentials", "status": "401"}"#)

        await expect(.tokenRejected)
        #expect(GitHubError.tokenRejected.localizedDescription.contains("may have expired"))
    }

    @Test func aTokenWithoutPermissionSaysWhatIsNeeded() async {
        await http.reply(
            status: 403,
            headers: ["X-Accepted-GitHub-Permissions": "pull_requests=read", "X-RateLimit-Remaining": "4999"],
            json: #"{"message": "Resource not accessible by personal access token"}"#)

        let error = GitHubError.insufficientAccess(
            permissions: "pull_requests=read", message: "Resource not accessible by personal access token")
        await expect(error)
        #expect(error.localizedDescription
            == "The GitHub token does not have enough access. It needs: pull_requests=read.")
    }

    @Test func aMissingRepositoryAndAMissingItemAreToldApart() async throws {
        await http.reply(status: 404, json: #"{"message": "Not Found"}"#)
        await expect(.repositoryNotFound(repository))

        for status in [404, 410] {
            await http.reply(status: status, json: #"{"message": "Not Found"}"#)
            await #expect(throws: GitHubError.itemNotFound(repository, number: 7)) {
                try await client.comments(on: 7, in: repository, validator: nil)
            }
        }
    }

    @Test func otherErrorsCarryGitHubsMessage() async {
        await http.reply(status: 410, json: #"{"message": "Issues are disabled for this repo"}"#)
        await expect(.http(status: 410, message: "Issues are disabled for this repo"))

        await http.reply(status: 502, json: "<html>")
        await expect(.http(status: 502, message: nil))
    }

    @Test func aBrokenConnectionIsUnreachableAndACancelledReadIsCancelled() async {
        await http.fail(with: URLError(.notConnectedToInternet))
        await expect(.unreachable)

        await http.fail(with: URLError(.cancelled))
        await #expect(throws: CancellationError.self) {
            try await client.pullRequests(in: repository, updatedSince: nil, validator: nil)
        }
    }

    // MARK: Redirects and the token

    @Test func aRenamedRepositoryIsFollowed() async throws {
        await http.reply(status: 301, headers: ["Location": "https://api.github.com/repositories/42/pulls"])
        await http.reply(headers: ["ETag": "\"new\""], json: "[]")

        let answer = try await client.pullRequests(
            in: repository, updatedSince: nil, validator: GitHubValidator(rawValue: "\"old\""))

        #expect(answer == .changed([], validator: GitHubValidator(rawValue: "\"new\"")))
        let last = await http.requests.last
        #expect(last?.url?.absoluteString == "https://api.github.com/repositories/42/pulls")
        #expect(last?.value(forHTTPHeaderField: "If-None-Match") == "\"old\"")
    }

    @Test(arguments: ["https://example.com/pulls", "http://api.github.com/pulls", "https://api.github.com:8443/pulls"])
    func theTokenIsSentOnlyToGitHub(address: String) async {
        await http.reply(status: 302, headers: ["Location": address])
        await expect(.invalidResponse)

        await http.reply(headers: ["Link": "<\(address)>; rel=\"next\""], json: "[]")
        await expect(.invalidResponse)

        #expect(await http.requests.allSatisfy { $0.url?.host() == "api.github.com" })
        #expect(await http.requests.count == 2)
    }

    @Test func anEndlessRedirectIsAnError() async {
        await http.replyToAll(status: 301, headers: ["Location": "https://api.github.com/repositories/42/pulls"])

        await expect(.invalidResponse)
    }

    @Test func theTokenIsInNoErrorOrDescription() async throws {
        let secret = "github_pat_secret"
        let body = #"{"message": "What is \#(secret)?"}"#
        for status in [401, 403, 404, 410, 422, 429, 500] {
            await http.reply(status: status, headers: ["X-Accepted-GitHub-Permissions": secret], json: body)
            do {
                _ = try await client.pullRequests(in: repository, updatedSince: nil, validator: nil)
                Issue.record("\(status) must fail")
            } catch {
                #expect(!printed(error).contains(secret), "\(status)")
                #expect(!error.localizedDescription.contains(secret), "\(status)")
            }
        }
        let token = GitHubToken(secret)
        #expect(!printed(token).contains(secret))
        #expect(!printed([token as GitHubToken?]).contains(secret))
        #expect(!printed(GitHubRESTClient { token }).contains(secret))
    }

    // MARK: Support

    private func printed(_ value: Any) -> String {
        var dumped = ""
        dump(value, to: &dumped)
        return "\(value) \(String(reflecting: value)) \(dumped)"
    }

    private func expect(_ error: GitHubError, sourceLocation: SourceLocation = #_sourceLocation) async {
        await #expect(throws: error, sourceLocation: sourceLocation) {
            try await client.pullRequests(in: repository, updatedSince: nil, validator: nil)
        }
    }
}
