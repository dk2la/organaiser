import Foundation
import OrganaiserCore
import Testing

/// Pull requests are linked to the Tasks they name.
struct GitHubLinkTests {
    // MARK: Which Tasks

    /// Branch, title and description of a pull request, and the Tasks it is linked to with what merging means.
    @Test(arguments: [
        ("feature/work-1-login", "Login", "", ["WORK-1 closing"]),
        ("change", "WORK-2: login", "", ["WORK-2 closing"]),
        ("change", "Login", "Fixes WORK-1, WORK-2 and WORK-3", ["WORK-1 closing", "WORK-2 closing", "WORK-3 closing"]),
        ("change", "Login", "Part of WORK-1", ["WORK-1 notClosing"]),
        ("change", "Login", "Relates to WORK-1", ["WORK-1 relation"]),
        ("change", "Login", "See WORK-1 for more", []),
        ("work-1", "Login", "skip WORK-1", []),
        ("work-1", "Login", "Ref WORK-1. Closes work-3", ["WORK-1 notClosing", "WORK-3 closing"]),
        ("change", "WORK-99 and UTF-8", "Fixes ORG-1", []),
        ("change", "T-1 loose", "", ["T-1 closing"])
    ])
    func aPullRequestIsLinkedToTheTasksItNames(
        branch: String, title: String, body: String, expected: [String]
    ) async throws {
        let bed = try await GitHubBed()
        _ = try await bed.commands.execute(CreateTask(title: "Loose"), as: .user)
        await bed.set(try bed.pullRequest(12, title: title, branch: branch, body: body))

        try await bed.refresh()

        var found: [String] = []
        for task in ["T-1", "WORK-1", "WORK-2", "WORK-3"] {
            found += try await bed.links(task).map { "\(task) \($0.mention.rawValue)" }
        }
        #expect(found == expected)
    }

    @Test func anEarlierTaskKeyLinksTheTaskAndBothKeysMakeOneLink() async throws {
        let bed = try await GitHubBed()
        _ = try await bed.commands.execute(ChangeProjectKey(projectKey: "WORK", newKey: "JOB"), as: .user)
        await bed.set(
            try bed.pullRequest(1, branch: "work-1"),
            try bed.pullRequest(2, branch: "work-2", body: "Part of JOB-2"))

        try await bed.refresh()

        #expect(try await bed.numbers("JOB-1") == [1])
        #expect(try await bed.links("JOB-2").map(\.mention.known) == [.notClosing])
    }

    @Test func aTaskThatArrivesAfterThePullRequestIsLinkedAlthoughNothingChangedOnGitHub() async throws {
        let bed = try await GitHubBed()
        await bed.set(try bed.pullRequest(7, branch: "work-4"))
        #expect(try await bed.refresh().changedLinks == 0)

        _ = try await bed.commands.execute(CreateTask(title: "Four", projectKey: "WORK"), as: .user)

        #expect(try await bed.refresh().changedLinks == 1)
        #expect(try await bed.numbers("WORK-4") == [7])
    }

    @Test func aTaskInTrashIsNotLinkedUntilItIsRestored() async throws {
        let bed = try await GitHubBed()
        await bed.set(try bed.pullRequest(7, branch: "work-1"))
        let task = try await bed.commands.execute(DeleteTask(task: "WORK-1"), as: .user)
        #expect(try await bed.refresh().changedLinks == 0)

        _ = try await bed.commands.execute(RestoreFromTrash(item: task.id), as: .user)
        try await bed.refresh()
        #expect(try await bed.numbers("WORK-1") == [7])
    }

    // MARK: What a link knows

    @Test func aTaskShowsItsPullRequestsAndFollowsTheirState() async throws {
        let bed = try await GitHubBed()
        let start = bed.clock.now
        await bed.set(try bed.pullRequest(12, title: "Login", branch: "work-1", isDraft: true))
        try await bed.refresh()

        let draft = try #require(try await bed.links("WORK-1").first)
        #expect(draft.state.known == .draft)
        #expect(draft.repository == "dk2la/organaiser")
        #expect(draft.title == "Login")
        #expect(draft.targetBranch == "develop")
        #expect(draft.address.absoluteString == "https://github.com/dk2la/organaiser/pull/12")
        #expect(draft.draftedAt == start)
        #expect(draft.openedAt == nil)

        await bed.set(try bed.pullRequest(12, title: "Login", branch: "work-1", minute: 5))
        try await bed.refresh()
        await bed.set(try bed.pullRequest(12, title: "Login", branch: "work-1", isReviewRequested: true, minute: 10))
        try await bed.refresh()
        await bed.set(try bed.pullRequest(12, title: "Login form", branch: "work-1", state: .merged, minute: 20))
        try await bed.refresh()

        let details = try await bed.commands.execute(GetTask(task: "WORK-1"), as: .user)
        let merged = try #require(details.links.first)
        #expect(details.links.count == 1)
        #expect(merged.id == draft.id)
        #expect(merged.title == "Login form")
        #expect(merged.state.known == .merged)
        #expect(merged.openedAt == start + 5 * 60)
        #expect(merged.reviewRequestedAt == start + 10 * 60)
        #expect(merged.mergedAt == start + 20 * 60)
        #expect(details.timeline.items.map(\.text).suffix(4) == [
            "Linked pull request #12 “Login”",
            "Pull request #12 “Login” was opened",
            "Pull request #12 “Login” waits for a review",
            "Pull request #12 “Login form” was merged"
        ])
    }

    @Test func aCommentOnGitHubOrTheSameAnswerAgainWritesNothing() async throws {
        let bed = try await GitHubBed()
        await bed.set(try bed.pullRequest(1, branch: "work-1"))
        try await bed.refresh()
        let entries = try await bed.log().count

        await bed.set(try bed.pullRequest(1, branch: "work-1", body: "More words", minute: 3))

        #expect(try await bed.refresh().changedLinks == 0)
        #expect(try await bed.refresh().changedLinks == 0)
        #expect(try await bed.log().count == entries)
    }

    @Test func openPullRequestsComeFirst() async throws {
        let bed = try await GitHubBed()
        await bed.set(
            try bed.pullRequest(1, branch: "work-1", state: .closed),
            try bed.pullRequest(2, branch: "work-1"))
        try await bed.refresh()
        #expect(try await bed.numbers("WORK-1") == [2, 1])
    }

    /// Whoever can open a pull request can name a Task, so a link says who that was.
    @Test func aLinkSaysWhetherACollaboratorOpenedThePullRequest() async throws {
        let bed = try await GitHubBed()
        await bed.set(
            try bed.pullRequest(1, branch: "work-1", by: .member), try bed.pullRequest(2, branch: "work-2", by: .other))
        try await bed.refresh()
        #expect(try await bed.links("WORK-1").map(\.isByCollaborator) == [true])
        #expect(try await bed.links("WORK-2").map(\.isByCollaborator) == [false])
    }

    // MARK: Removing

    @Test func aRemovedLinkStaysRemovedUntilThatIsUndone() async throws {
        let bed = try await GitHubBed()
        await bed.set(try bed.pullRequest(12, title: "Login", branch: "work-1"))
        try await bed.refresh()
        let link = try #require(try await bed.links("WORK-1").first)

        _ = try await bed.commands.execute(RemoveGitHubLink(link: link.id), as: .user)
        #expect(try await bed.log().first?.summary
            == "Removed the link to pull request #12 “Login” from Task WORK-1")
        await bed.set(try bed.pullRequest(12, title: "Login 2", branch: "work-1", minute: 5))
        try await bed.refresh()
        #expect(try await bed.links("WORK-1").isEmpty)
        await #expect(throws: CommandError.self) {
            _ = try await bed.commands.execute(RemoveGitHubLink(link: link.id), as: .user)
        }

        _ = try await bed.commands.execute(UndoLastChange(), as: .user)
        try await bed.refresh()
        #expect(try await bed.links("WORK-1").map(\.title) == ["Login 2"])
    }

    @Test func undoingTheLinkOfTheAutomaticActorRemovesItForGood() async throws {
        let bed = try await GitHubBed()
        await bed.set(try bed.pullRequest(12, branch: "work-1"))
        try await bed.refresh()

        try await bed.undoLast()
        try await bed.refresh()
        #expect(try await bed.links("WORK-1").isEmpty)

        try await bed.undoLast()
        #expect(try await bed.numbers("WORK-1") == [12])
    }

    @Test func whatHappenedOnGitHubCannotBeUndone() async throws {
        let bed = try await GitHubBed()
        await bed.set(try bed.pullRequest(12, branch: "work-1"))
        try await bed.refresh()
        await bed.set(try bed.pullRequest(12, branch: "work-1", state: .merged, minute: 5))
        try await bed.refresh()

        await #expect(throws: CommandError.self) { try await bed.undoLast() }
        #expect(try await bed.links("WORK-1").first?.state.known == .merged)
    }

    @Test func aSkipWordAddedLaterRemovesTheLinkAndOneThatOnlyLostItsKeyStays() async throws {
        let bed = try await GitHubBed()
        await bed.set(try bed.pullRequest(1, branch: "work-1"), try bed.pullRequest(2, title: "WORK-2"))
        try await bed.refresh()
        await bed.set(
            try bed.pullRequest(1, branch: "work-1", body: "Ignore WORK-1", minute: 5),
            try bed.pullRequest(2, title: "Other", minute: 5))
        try await bed.refresh()
        #expect(try await bed.links("WORK-1").isEmpty)
        #expect(try await bed.links("WORK-2").map(\.title) == ["Other"])
    }

    @Test func aTaskDeletedForGoodTakesItsLinksAlong() async throws {
        let bed = try await GitHubBed()
        await bed.set(try bed.pullRequest(1, branch: "work-1"), try bed.pullRequest(2, branch: "work-1"))
        try await bed.refresh()
        let link = try #require(try await bed.links("WORK-1").first)
        _ = try await bed.commands.execute(RemoveGitHubLink(link: link.id), as: .user)
        _ = try await bed.commands.execute(DeleteTask(task: "WORK-1"), as: .user)

        _ = try await bed.commands.execute(EmptyTrash(), as: .user)
        try await bed.refresh()

        let left = try await bed.store.load().filter { [.gitHubLink, .gitHubLinkRemoval].contains($0.id.kind) }
        #expect(left.isEmpty)
    }

    @Test func undoingATaskThatHasALinkIsRefused() async throws {
        let bed = try await GitHubBed()
        _ = try await bed.commands.execute(CreateTask(title: "Four", projectKey: "WORK"), as: .user)
        let entry = try #require(try await bed.log().first)
        await bed.set(try bed.pullRequest(1, branch: "work-4"))
        try await bed.refresh()
        let error = await #expect(throws: CommandError.self) {
            try await bed.commands.execute(UndoChange(entryID: entry.id), as: .user)
        }
        #expect(error?.localizedDescription.contains("pull request #1") == true)
    }

    // MARK: The refresh

    @Test func theAutomaticActorMakesTheChangesInOneEntryWhoeverAsked() async throws {
        let bed = try await GitHubBed()
        await bed.set(try bed.pullRequest(1, title: "A", branch: "work-1"), try bed.pullRequest(2, branch: "work-2"))
        let entries = try await bed.log().count

        try await bed.refresh(as: .agent(name: "Claude"))

        let log = try await bed.log()
        #expect(log.count == entries + 1)
        #expect(log.first?.actor == .automatic(rule: .gitHub))
        #expect(log.first?.arguments == "{}")
        #expect(log.first?.summary.contains("Linked pull request #1 “A” to Task WORK-1") == true)
    }

    @Test func manyPullRequestsAreLinkedInParts() async throws {
        let bed = try await GitHubBed()
        let many = try (1...130).map { try bed.pullRequest($0, branch: "work-1") }
        await bed.gitHub.set(many, in: GitHubBed.repository)

        let first = try await bed.refresh()
        #expect(first.changedLinks == 100)
        #expect(first.hasMore)
        let second = try await bed.refresh()
        #expect(second.changedLinks == 30)
        #expect(!second.hasMore)
        #expect(try await bed.links("WORK-1").count == 130)
    }

    // MARK: Views

    @Test func tasksAreFilteredByTheirPullRequests() async throws {
        let bed = try await GitHubBed()
        await bed.set(
            try bed.pullRequest(1, branch: "work-1", isReviewRequested: true),
            try bed.pullRequest(2, branch: "work-2", state: .merged))
        try await bed.refresh()
        let titles = { (condition: TaskCondition) in
            let query = ViewQuery(filter: TaskFilter(conditions: [condition]), closed: .all)
            return Set(try await bed.commands.execute(ListTasks(query), as: .user).groups.flatMap(\.tasks).map(\.title))
        }
        #expect(try await titles(TaskCondition(.link, .includesAny, ["open"])) == ["One"])
        #expect(try await titles(TaskCondition(.link, .includesAny, ["reviewRequested", "merged"])) == ["One", "Two"])
        #expect(try await titles(TaskCondition(.link, .hasAny)) == ["One", "Two"])
        #expect(try await titles(TaskCondition(.link, .hasNone)) == ["Three"])
    }

    @Test func theFilterIsOfferedOnlyWhereARepositoryIsConnected() async throws {
        let bed = try await GitHubBed(connected: false)
        #expect(try await bed.commands.execute(ListTaskProperties(), as: .user)[.link]?.isUsed == false)
        _ = try await bed.commands.execute(ConnectRepository(projectKey: "WORK", repository: "a/b"), as: .user)
        #expect(try await bed.commands.execute(ListTaskProperties(), as: .user)[.link]?.isUsed == true)
    }
}
