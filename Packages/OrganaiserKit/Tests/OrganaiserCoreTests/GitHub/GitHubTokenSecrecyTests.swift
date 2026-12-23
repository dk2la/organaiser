import Foundation
import OrganaiserCore
import Testing

/// The token goes to GitHub and nowhere else.
struct GitHubTokenSecrecyTests {
    private let secret = "github_pat_11SECRET"

    @Test func theTokenIsInNoResultLogOrRecord() async throws {
        let http = CannedHTTP(), store = InMemoryTrackerStore()
        let clock = FixedWallClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let secret = secret
        let reader = GitHubReader(
            client: GitHubRESTClient(transport: http, clock: clock) { GitHubToken(secret) }, clock: clock)
        let commands = CommandLayer(store: store, clock: clock, gitHub: reader)
        _ = try await commands.execute(CreateProject(name: "Org", key: "ORG", starterTasks: ["One"]), as: .user)
        _ = try await commands.execute(ConnectRepository(projectKey: "ORG", repository: "a/b"), as: .user)
        // GitHub repeats the token in its answer.
        await http.reply(status: 403, json: #"{"message": "\#(secret) may not do this"}"#)
        await http.reply(json: #"{"id": 42}"#)
        await http.reply(json: "[\(Canned.pullRequest(number: 1, extra: #""author_association": "OWNER""#))]")

        let refused = try await commands.execute(RefreshGitHub(), as: .agent(name: "Claude"))
        let read = try await commands.execute(RefreshGitHub(), as: .agent(name: "Claude"))

        #expect(refused.repositories.first?.problem?.contains("[token]") == true)
        #expect(read.changedLinks == 1)
        #expect(try await commands.execute(ListGitHubLinks(task: "ORG-1"), as: .user).first?.isByCollaborator == true)
        #expect(await http.requests.allSatisfy { $0.url?.host() == "api.github.com" })
        let written = try [JSONEncoder().encode(refused), JSONEncoder().encode(read)]
            + (try await store.load()).map { try JSONEncoder().encode($0) }
        #expect(written.allSatisfy { $0.range(of: Data("SECRET".utf8)) == nil })
    }
}
