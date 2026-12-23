import Foundation
@testable import OrganaiserCore
import Testing

/// Issues of a connected repository become Tasks, and which ones do.
struct GitHubIssueTests {
    @Test func aNewIssueBecomesATask() async throws {
        let bed = try await GitHubBed.withIssues()
        await bed.set(try bed.issue(7, "Login fails", body: "Steps:\r\n\r\n1. Open\r\n", labels: ["bug"], minute: 2))

        let sync = try await bed.sync()

        #expect(sync.newTasks == 1)
        let details = try await bed.details("WORK-4")
        #expect(details.task.title == "Login fails")
        #expect(details.task.description == "Steps:\n\n1. Open")
        #expect(details.status.category == .backlog)
        #expect(details.labels.map(\.name) == ["bug"])
        #expect(details.labels.map(\.color) == [.red])
        #expect(details.task.createdAt == GitHubBed.start + 60)
        #expect(details.issue?.address.absoluteString == "https://github.com/dk2la/organaiser/issues/7")
        #expect(details.issue?.number == 7)
    }

    @Test func nothingIsReadUntilItIsSwitchedOnAndAfterItIsSwitchedOff() async throws {
        let bed = try await GitHubBed()
        await bed.set(try bed.issue(7))
        #expect(try await bed.sync().newTasks == 0)
        try await bed.refresh()
        #expect(await bed.gitHub.requestCount == 2)
        #expect(try await bed.taken().isEmpty)

        try await bed.switchIssues(true)
        await bed.set(try bed.issue(7), try bed.issue(8, "New", made: 5, minute: 5))
        try await bed.sync()
        #expect(try await bed.taken() == ["WORK-4 New"])

        try await bed.switchIssues(false)
        await bed.set(try bed.issue(8, "Newer", made: 5, minute: 9), try bed.issue(9, made: 9, minute: 9))
        try await bed.sync()
        #expect(try await bed.taken() == ["WORK-4 New"])
    }

    /// As in Linear only new ones by default; the open ones can be brought in too.
    @Test func issuesFromBeforeAreBroughtInOnlyWhenAskedForAndWhileTheyAreOpen() async throws {
        let bed = try await GitHubBed.withIssues()
        await bed.set(
            try bed.issue(1, "Old", made: -90_000, minute: -80_000),
            try bed.issue(2, "Old and closed", state: .completed, made: -90_000, minute: -80_000),
            try bed.issue(3, "New", made: 1))
        try await bed.sync()
        #expect(try await bed.taken() == ["WORK-4 New"])

        try await bed.switchIssues(true, includesOlder: true)
        try await bed.sync()

        #expect(try await bed.taken() == ["WORK-4 New", "WORK-5 Old"])
    }

    @Test func anIssueThatIsAlreadyClosedBecomesAClosedTask() async throws {
        let bed = try await GitHubBed.withIssues()
        await bed.set(
            try bed.issue(1, state: .completed, made: 1, minute: 3), try bed.issue(2, state: .notPlanned, made: 2))
        try await bed.sync()
        #expect(try await bed.details("WORK-4").status.category == .completed)
        #expect(try await bed.details("WORK-4").task.doneAt == GitHubBed.start + 180)
        #expect(try await bed.details("WORK-5").status.category == .canceled)
    }

    @Test func anIssueReadTwiceGivesOneTaskAndWritesNothing() async throws {
        let bed = try await GitHubBed.withIssues()
        await bed.set(try bed.issue(7, comments: 1))
        await bed.gitHub.set([try bed.comment(1, "Me too")], on: 7, in: GitHubBed.repository)
        try await bed.sync()
        let entries = try await bed.log().count

        #expect(try await bed.sync().newTasks == 0)
        // Somebody was assigned: only the time is new.
        await bed.set(try bed.issue(7, comments: 1, minute: 9))
        #expect(try await bed.sync().changedTasks == 0)

        #expect(try await bed.taken() == ["WORK-4 Bug"])
        #expect(try await bed.log().count == entries)
        // And without a change on GitHub not even the Comments are read again.
        let requests = await bed.gitHub.requestCount
        try await bed.sync()
        #expect(await bed.gitHub.requestCount == requests + 3)
    }

    @Test func manyIssuesComeInSeveralParts() async throws {
        let bed = try await GitHubBed.withIssues()
        await bed.set(try (1...130).map { try bed.issue($0, "Issue \($0)", comments: 1, made: Double($0)) })
        for number in 1...130 {
            await bed.gitHub.set([try bed.comment(number, "Yes")], on: number, in: GitHubBed.repository)
        }
        let first = try await bed.sync()
        #expect(first.hasMore)
        #expect(first.newTasks <= 50)

        await bed.commands.followGitHubIssues(as: .user)

        #expect(try await bed.taken().count == 130)
        #expect(try await bed.taken().first == "WORK-4 Issue 1")
        for key in ["WORK-4", "WORK-133"] {
            #expect(try await bed.commands.execute(ListComments(task: key), as: .user).count == 1)
        }
    }

    /// One Activity log entry has to stay small enough for iCloud.
    @Test func longTextsAreSpreadOverSeveralEntries() async throws {
        let bed = try await GitHubBed.withIssues()
        let long = String(repeating: "x", count: 60_000)
        await bed.set(try bed.issue(1, body: long, comments: 9))
        await bed.gitHub.set(try (1...9).map { try bed.comment($0, long) }, on: 1, in: GitHubBed.repository)

        #expect(try await bed.sync().hasMore)
        await bed.commands.followGitHubIssues(as: .user)

        #expect(try await bed.commands.execute(ListComments(task: "WORK-4"), as: .user).count == 9)
        for entry in try await bed.log() { #expect(try JSONEncoder().encode(entry).count < 700_000) }
    }

    @Test func aTaskKeyOrAMagicWordInAnIssueDoesNothing() async throws {
        let bed = try await GitHubBed.withIssues()
        await bed.set(try bed.issue(1, "Fixes WORK-1", body: "Closes WORK-2, duplicate of WORK-3 /delete", comments: 1))
        await bed.gitHub.set([try bed.comment(1, "Fixes WORK-1")], on: 1, in: GitHubBed.repository)
        try await bed.refresh()
        try await bed.sync()
        for key in ["WORK-1", "WORK-2", "WORK-3", "WORK-4"] {
            let details = try await bed.details(key)
            #expect(details.status.category == .backlog)
            #expect(details.links.isEmpty && details.relations.isEmpty)
        }
    }

    // MARK: Projects

    @Test func onlyOneProjectTakesTheIssuesOfARepository() async throws {
        let bed = try await GitHubBed.withIssues()
        try await bed.run(CreateProject(name: "Home", key: "HOME"))
        try await bed.run(ConnectRepository(projectKey: "HOME", repository: "dk2la/organaiser"))

        await #expect(throws: CommandError.self) { try await bed.switchIssues(true, project: "HOME") }
        try await bed.switchIssues(false)
        try await bed.switchIssues(true, project: "HOME")

        await bed.set(try bed.issue(1, made: 1))
        try await bed.sync()
        #expect(try await bed.taken() == ["HOME-1 Bug"])
    }

    @Test func aRepositoryThatIsNotConnectedCannotBeSwitchedOn() async throws {
        let bed = try await GitHubBed()
        await #expect(throws: CommandError.self) { try await bed.switchIssues(true, repository: "dk2la/site") }
    }

    @Test func switchingItOnAndOffIsInTheActivityLogAndUndone() async throws {
        let bed = try await GitHubBed.withIssues()
        #expect(try await bed.log().first?.summary == "New issues of “dk2la/organaiser” become Tasks")
        try await bed.undoLast()
        #expect(try await bed.commands.execute(ListRepositories(), as: .user).first?.issuesSince == nil)
    }

    // MARK: Deleted Tasks

    @Test func aTaskInTrashStaysThereAndCatchesUpWhenItIsRestored() async throws {
        let bed = try await GitHubBed.withIssues()
        await bed.set(try bed.issue(7))
        try await bed.sync()
        let id = try await bed.details("WORK-4").task.id
        try await bed.run(DeleteTask(task: "WORK-4"))

        await bed.set(try bed.issue(7, "Worse bug", minute: 9))
        #expect(try await bed.sync().changedTasks == 0)
        #expect(try await bed.taken().isEmpty)

        try await bed.run(RestoreFromTrash(item: id))
        try await bed.sync()
        #expect(try await bed.taken() == ["WORK-4 Worse bug"])
    }

    @Test func aTaskDeletedForGoodDoesNotComeBack() async throws {
        let bed = try await GitHubBed.withIssues()
        await bed.set(try bed.issue(7))
        try await bed.sync()
        try await bed.run(DeleteTask(task: "WORK-4"))
        try await bed.run(EmptyTrash())

        await bed.set(try bed.issue(7, "Worse bug", minute: 9))
        #expect(try await bed.sync().newTasks == 0)
        #expect(try await bed.taken().isEmpty)
    }

    @Test func undoingTheNewTaskKeepsItAwayAndUndoingThatBringsItBack() async throws {
        let bed = try await GitHubBed.withIssues()
        await bed.set(try bed.issue(7))
        try await bed.sync()

        try await bed.undoLast()
        try await bed.sync()
        #expect(try await bed.taken().isEmpty)

        try await bed.undoLast()
        #expect(try await bed.taken() == ["WORK-4 Bug"])
        await bed.set(try bed.issue(7, "Worse bug", minute: 9))
        try await bed.sync()
        #expect(try await bed.taken() == ["WORK-4 Worse bug"])
    }

    @Test func aTaskStaysWhenItsIssueCannotBeFound() async throws {
        let bed = try await GitHubBed.withIssues()
        await bed.set(try bed.issue(7, comments: 1), try bed.issue(8, "Other", made: 2))
        await bed.gitHub.set([try bed.comment(1, "Hi")], on: 7, in: GitHubBed.repository)
        try await bed.sync()

        await bed.set([])
        try await bed.sync()
        await bed.gitHub.fail(with: .repositoryNotFound(GitHubBed.repository))
        let failed = try await bed.sync()

        #expect(failed.repositories.first?.problem != nil)
        #expect(try await bed.taken() == ["WORK-4 Bug", "WORK-5 Other"])
        #expect(try await bed.commands.execute(ListComments(task: "WORK-4"), as: .user).count == 1)
    }

    // MARK: Reading

    @Test func afterARestartNothingIsMissedAndNothingComesTwice() async throws {
        let progress = InMemoryGitHubProgressStore()
        let bed = try await GitHubBed.withIssues(progress: progress)
        await bed.set(try bed.issue(7))
        try await bed.sync()

        let later = try await GitHubBed(records: try await bed.store.load(), progress: progress)
        later.clock.advance(by: 200 * 24 * 3600)
        await later.set(
            try later.issue(7, "Worse bug", minute: 9), try later.issue(8, "New", made: 50_000, minute: 50_000))
        try await later.sync()

        #expect(try await later.taken() == ["WORK-4 Worse bug", "WORK-5 New"])
    }

    @Test func thePollerFollowsIssuesOnTheSameSchedule() async throws {
        let bed = try await GitHubBed.withIssues()
        await bed.set(try bed.issue(7))
        let poller = GitHubPoller(commands: bed.commands, clock: bed.clock) {}

        await poller.poll(after: nil)
        #expect(try await bed.taken() == ["WORK-4 Bug"])
        #expect(await bed.gitHub.requestCount == 3)
        #expect(try await bed.log().first?.actor == .automatic(rule: .gitHub))

        bed.clock.advance(by: 30)
        await poller.poll(after: bed.clock.now)
        #expect(await bed.gitHub.requestCount == 3)
    }

    @Test func commentsThatCannotBeReadHoldNothingUpForEver() async throws {
        let bed = try await GitHubBed.withIssues()
        await bed.set(try bed.issue(7, comments: 1))
        await bed.gitHub.fail(with: .unreachable)
        let failed = try await bed.sync()
        #expect(!failed.hasMore)
        #expect(try await bed.taken().isEmpty)

        await bed.gitHub.fail(with: nil)
        try await bed.sync()
        #expect(try await bed.taken() == ["WORK-4 Bug"])
    }

    @Test(arguments: [
        ("d73a4a", LabelColor.red), ("0075ca", .blue), ("a2eeef", .teal), ("008672", .teal), ("7057ff", .purple),
        ("cfd3d7", .gray), ("e4e669", .yellow), ("d876e3", .pink), ("0e8a16", .green), ("d93f0b", .orange),
        ("000000", .gray), ("ffffff", .gray), ("zzz", .gray)
    ])
    func aLabelGetsTheColorClosestToGitHubs(hex: String, color: LabelColor) {
        #expect(LabelColor(gitHub: hex) == color)
    }
}
