import Foundation
@testable import OrganaiserCore
import Testing

/// A connection is to one repository, whatever happens to its name on GitHub.
struct GitHubIdentityTests {
    private let newName = GitHubRepository(owner: "dk2la", name: "planner")

    private func repositories(_ bed: GitHubBed) async throws -> [ConnectedRepository] {
        try await bed.commands.execute(ListRepositories(), as: .user)
    }

    private func connect(_ bed: GitHubBed, _ project: String = "WORK", to name: GitHubRepository) async throws {
        try await bed.run(ConnectRepository(projectKey: project, repository: name.description))
    }

    @Test func theFirstReadTellsWhichRepositoryItIs() async throws {
        let bed = try await GitHubBed()
        await bed.gitHub.fail(.pullRequests, with: .unreachable)
        try await bed.refresh()
        #expect(try await repositories(bed).map(\.gitHubID) == [nil])

        await bed.gitHub.fail(.pullRequests, with: nil)
        try await bed.refresh()

        #expect(try await repositories(bed).map(\.gitHubID) == [41])
        #expect(try await bed.log().first?.summary == "Read the repository “dk2la/organaiser” for the first time")
        #expect(try await bed.log().first?.actor == .automatic(rule: .gitHub))
        await #expect(throws: CommandError.self) { try await bed.undoLast() }
    }

    @Test func connectingCanStillBeUndoneAfterItWasRead() async throws {
        let bed = try await GitHubBed()
        _ = try await bed.commands.execute(
            SetCommitLinking(projectKey: "WORK", repository: "dk2la/organaiser", isOn: true), as: .user)
        try await bed.refresh()
        _ = try await bed.commands.execute(UndoLastChange(), as: .user)
        // What it is connected to is not forgotten with that.
        #expect(try await repositories(bed).map(\.commitsSince) == [nil])
        #expect(try await repositories(bed).map(\.gitHubID) == [41])
        _ = try await bed.commands.execute(UndoLastChange(), as: .user)
        #expect(try await repositories(bed).isEmpty)
    }

    /// The owner renamed the account, and a stranger took the old name with a repository of the same name.
    @Test func anotherRepositoryUnderTheSameNameIsNotRead() async throws {
        let bed = try await GitHubBed.withIssues()
        _ = try await bed.commands.execute(
            SetCommitLinking(projectKey: "WORK", repository: "dk2la/organaiser", isOn: true), as: .user)
        try await bed.poll(try bed.pullRequest(1, branch: "work-1"))
        await bed.gitHub.replace(GitHubBed.repository)
        let commit = GitHubCommit(
            sha: "aaaaaaaaaa", message: "Fixes WORK-3",
            address: try #require(URL(string: "https://github.com/dk2la/organaiser/commit/a")),
            committedAt: bed.clock.now)
        await bed.gitHub.set([commit], on: nil, in: GitHubBed.repository)
        await bed.set(try bed.issue(7, "Theirs", made: 9, minute: 9))

        try await bed.poll(try bed.pullRequest(1, branch: "work-2", state: .merged))
        try await bed.sync()

        #expect(try await bed.links("WORK-2").isEmpty)
        #expect(try await bed.links("WORK-3").isEmpty)
        #expect(try await bed.status("WORK-1") == "In Progress")
        #expect(try await bed.taken().isEmpty)
        let status = try #require(try await bed.refresh().repositories.first)
        #expect(status.problem?.contains("another repository") == true)
        #expect(!status.needsToken)

        // Also after the app was started again.
        let restarted = try await GitHubBed(records: try await bed.store.load())
        await restarted.gitHub.replace(GitHubBed.repository)
        restarted.clock.advance(by: 3600)
        try await restarted.poll(try restarted.pullRequest(1, branch: "work-2", state: .merged))
        #expect(try await restarted.links("WORK-2").isEmpty)

        // Connecting it again says that this one is meant.
        try await bed.run(DisconnectRepository(projectKey: "WORK", repository: "dk2la/organaiser"))
        try await connect(bed, to: GitHubBed.repository)
        try await bed.poll()
        #expect(try await repositories(bed).map(\.gitHubID) == [42])
        #expect(try await bed.numbers("WORK-2") == [1])
    }

    /// One Project means the repository that had the name, another one the repository that has it now.
    @Test func eachConnectionSaysWhetherItsOwnRepositoryIsRead() async throws {
        let bed = try await GitHubBed.withIssues()
        try await bed.poll()
        await bed.gitHub.replace(GitHubBed.repository)
        try await bed.run(CreateProject(name: "Site", key: "SITE"))
        try await connect(bed, "SITE", to: GitHubBed.repository)
        await bed.set(try bed.issue(7, "Theirs", made: 9, minute: 9))

        let refresh = try await bed.refresh()
        try await bed.sync()

        #expect(refresh.repositories.map { $0.problem == nil }.sorted { $0 && !$1 } == [true, false])
        // The issues were wanted from the first one.
        #expect(try await bed.taken().isEmpty)
    }

    @Test func aRenamedRepositoryIsStillRead() async throws {
        let bed = try await GitHubBed()
        try await bed.poll(try bed.pullRequest(1, branch: "work-1"))
        await bed.gitHub.rename(GitHubBed.repository, to: newName)
        await bed.gitHub.set(
            [try bed.pullRequest(1, branch: "work-1", state: .merged, minute: 9)], in: GitHubBed.repository)
        try await bed.poll()
        #expect(try await bed.status("WORK-1") == "Done")
    }

    /// Connected under both names, and with more pull requests than one run links.
    @Test(.timeLimit(.minutes(1)), arguments: ["WORK", "SITE"])
    func aRepositoryConnectedUnderTwoNamesIsReadOnce(project: String) async throws {
        let bed = try await GitHubBed()
        try await bed.run(CreateProject(name: "Site", key: "SITE"))
        let many = try (1...120).map { try bed.pullRequest($0, branch: "work-1", minute: 1) }
        await bed.gitHub.set(many, in: GitHubBed.repository)
        let poller = GitHubPoller(commands: bed.commands, clock: bed.clock) {}
        await poller.poll(after: nil)
        await bed.gitHub.rename(GitHubBed.repository, to: newName)
        try await connect(bed, project, to: newName)
        try await bed.run(SetIssueSync(projectKey: project, repository: newName.description, isOn: true))

        for _ in 0..<4 {
            bed.clock.advance(by: 60)
            await poller.poll(after: bed.clock.now)
        }
        let changes = try await bed.log().count
        let requests = await bed.gitHub.requests.count { $0 == .pullRequests }
        await bed.gitHub.set(
            [try bed.pullRequest(200, branch: "work-2", minute: 10)] + many, in: newName)
        await bed.set([try bed.issue(7, made: 9, minute: 9)], in: newName)
        bed.clock.advance(by: 600)
        await poller.poll(after: bed.clock.now)

        // Linking it, moving the Task, and the new Task from the issue.
        #expect(try await bed.log().count == changes + 3)
        #expect(await bed.gitHub.requests.count { $0 == .pullRequests } == requests + 1)
        #expect(try await bed.status("WORK-2") == "In Progress")
        let statuses = try await bed.refresh().repositories
        #expect(statuses.map(\.repository) == ["dk2la/organaiser", "dk2la/planner"])
        #expect(statuses.allSatisfy { $0.problem == nil && $0.readAt != nil })
    }

    @Test func aRepositoryUnderItsOtherNameGivesItsIssuesToOneProjectToo() async throws {
        let bed = try await GitHubBed.withIssues()
        await bed.gitHub.rename(GitHubBed.repository, to: newName)
        try await bed.run(CreateProject(name: "Site", key: "SITE"))
        try await connect(bed, "SITE", to: newName)
        try await bed.refresh()
        await #expect(throws: CommandError.self) {
            try await bed.switchIssues(true, project: "SITE", repository: newName.description)
        }
    }
}
