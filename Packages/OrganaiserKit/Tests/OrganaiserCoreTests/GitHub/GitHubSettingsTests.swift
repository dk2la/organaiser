import Foundation
@testable import OrganaiserCore
import Testing

@MainActor
struct GitHubSettingsTests {
    private func settings(_ bed: GitHubBed) async throws -> GitHubSettingsModel {
        let projects = try await bed.commands.execute(ListProjects(), as: .user)
        let settings = GitHubSettingsModel(
            commands: bed.commands, project: try #require(projects.first { $0.key == "WORK" }).id)
        await settings.refresh()
        return settings
    }

    @Test func aRepositoryIsConnectedReadAndDisconnected() async throws {
        let bed = try await GitHubBed(
            connected: false, tokens: InMemoryGitHubTokenStore(GitHubToken("github_pat_0123456789")))
        let settings = try await settings(bed)
        await bed.set(try bed.pullRequest(1, title: "WORK-1"))

        settings.newRepository = "https://github.com/dk2la/organaiser"
        await settings.connect()

        #expect(settings.newRepository.isEmpty)
        #expect(settings.rows.map(\.repository.repository) == ["dk2la/organaiser"])
        #expect(settings.rows.first?.status?.readAt != nil)
        #expect(!settings.needsToken)
        #expect(try await bed.numbers("WORK-1") == [1])

        await settings.disconnect(try #require(settings.rows.first))

        #expect(settings.rows.isEmpty)
    }

    @Test func newAndOlderIssuesAreSwitchedOnAndReadAtOnce() async throws {
        let bed = try await GitHubBed()
        await bed.set(try bed.issue(1, "Old", made: -90, minute: -90))
        let settings = try await settings(bed)
        let row = try #require(settings.rows.first)

        await settings.setIssueSync(of: row, to: true)
        #expect(settings.rows.first?.repository.issuesSince != nil)
        #expect(try await bed.taken().isEmpty)
        await settings.setIncludesOlderIssues(of: row, to: true)
        #expect(try await bed.taken() == ["WORK-4 Old"])

        await settings.setIssueSync(of: row, to: false)
        #expect(settings.rows.first?.repository.issuesSince == nil)
        #expect(settings.errorMessage == nil)
        #expect(try await bed.taken() == ["WORK-4 Old"])
    }

    @Test func whatIsNoRepositoryIsRefusedAndStaysToBeCorrected() async throws {
        let settings = try await settings(try await GitHubBed(connected: false))

        settings.newRepository = "organaiser"
        await settings.connect()

        #expect(settings.rows.isEmpty)
        #expect(settings.newRepository == "organaiser")
        #expect(settings.errorMessage?.contains("owner/name") == true)
    }

    @Test func aNewTokenIsKeptShownMaskedAndTriedAtOnce() async throws {
        let tokens = InMemoryGitHubTokenStore(GitHubToken("github_pat_old_token"))
        let bed = try await GitHubBed(tokens: tokens)
        let settings = try await settings(bed)
        await bed.gitHub.fail(with: .tokenRejected)
        await settings.read()
        #expect(settings.rows.first?.status?.problem?.contains("expired") == true)
        #expect(settings.needsToken)

        await bed.gitHub.fail(with: nil)
        await settings.saveToken("  github_pat_new_wxyz\n")

        #expect(try tokens.token()?.secret == "github_pat_new_wxyz")
        #expect(settings.maskedToken == "••••wxyz")
        #expect(settings.rows.first?.status?.problem == nil)
        #expect(!settings.needsToken)
    }

    @Test func aRemovedTokenIsGone() async throws {
        let tokens = InMemoryGitHubTokenStore(GitHubToken("github_pat_old_token"))
        let settings = try await settings(try await GitHubBed(tokens: tokens))

        await settings.removeToken()

        #expect(try tokens.token() == nil)
        #expect(settings.maskedToken == nil)
        #expect(settings.needsToken)
    }

    @Test func theIPhoneShowsTheRepositoriesWithoutReadingThem() async throws {
        let commands = CommandLayer(store: InMemoryTrackerStore(), clock: SystemWallClock())
        let project = try await commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        let settings = GitHubSettingsModel(commands: commands, project: project.id)

        settings.newRepository = "dk2la/organaiser"
        await settings.connect()

        #expect(settings.rows.map(\.repository.repository) == ["dk2la/organaiser"])
        #expect(settings.rows.first?.status == nil)
        #expect(settings.errorMessage == nil)
        #expect(!settings.needsToken)
    }
}
