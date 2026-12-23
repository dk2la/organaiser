import Foundation
import OrganaiserCore
import Testing

/// Which repository an answer is about, and who a pull request comes from; no network.
struct GitHubRESTClientOriginTests {
    private let repository = GitHubRepository(owner: "dk2la", name: "organaiser")
    private let http = CannedHTTP()

    private var client: GitHubRESTClient {
        GitHubRESTClient(transport: http) { GitHubToken("github_pat_secret") }
    }

    @Test func theIDOfARepositoryIsReadAlsoAfterItWasRenamed() async throws {
        await http.reply(status: 301, headers: ["Location": "https://api.github.com/repositories/42"])
        await http.reply(headers: ["ETag": "\"a\""], json: #"{"id": 42, "full_name": "dk2la/new"}"#)

        let answer = try await client.repositoryID(of: repository, validator: nil)

        #expect(answer == .changed(42, validator: GitHubValidator(rawValue: "\"a\"")))
        #expect(await http.requests.first?.url?.path() == "/repos/dk2la/organaiser")
    }

    /// Only who may push to the repository can open one from a branch of it. An app may repeat what outsiders wrote.
    @Test(arguments: [
        (#"{"id": 1}"#, "User", "CONTRIBUTOR", true), (#"{"id": 2}"#, "User", "CONTRIBUTOR", false),
        ("null", "User", "NONE", false), (#"{"id": 1}"#, "Bot", "CONTRIBUTOR", false),
        (#"{"id": 2}"#, "User", "MEMBER", true)
    ])
    func aPullRequestIsFromACollaboratorByItsAuthorOrItsBranch(
        head: String, user: String, association: String, expected: Bool
    ) async throws {
        await http.reply(json: Canned.pullRequest(number: 4, extra: #"""
            "head": {"ref": "a", "repo": \#(head)}, "base": {"ref": "b", "repo": {"id": 1}},
            "user": {"type": "\#(user)"}, "author_association": "\#(association)"
            """#))
        let found = try await client.pullRequest(4, in: repository, validator: nil).value
        #expect(found?.isByCollaborator == expected)
    }
}
