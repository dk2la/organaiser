import Foundation
@testable import OrganaiserCore
import Testing

/// Tasks move when their pull requests do.
struct StatusRuleTests {
    // MARK: The defaults

    @Test func aTaskIsInProgressWhenItsPullRequestOpensAndDoneWhenItMerges() async throws {
        let bed = try await GitHubBed()
        try await bed.poll(try bed.pullRequest(1, title: "Login", branch: "work-1", isDraft: true))
        #expect(try await bed.status("WORK-1") == "Backlog")
        try await bed.poll(try bed.pullRequest(1, title: "Login", branch: "work-1"))
        #expect(try await bed.status("WORK-1") == "In Progress")
        try await bed.poll(try bed.pullRequest(1, title: "Login", branch: "work-1", isReviewRequested: true))
        #expect(try await bed.status("WORK-1") == "In Progress")
        try await bed.poll(try bed.pullRequest(1, title: "Login", branch: "work-1", state: .merged))
        #expect(try await bed.status("WORK-1") == "Done")

        let last = try #require(try await bed.log().first)
        #expect(last.actor == .automatic(rule: .gitHub))
        #expect(last.summary == "Moved Task WORK-1 “One”, pull request #1 “Login” was merged")
        let timeline = try await bed.commands.execute(GetTask(task: "WORK-1"), as: .user).timeline
        #expect(timeline.items.map(\.text).contains(
            "Moved from “In Progress” to “Done”, pull request #1 “Login” was merged"))
    }

    @Test func aTaskWithoutAProjectFollowsTheDefaults() async throws {
        let bed = try await GitHubBed()
        _ = try await bed.commands.execute(CreateTask(title: "Loose"), as: .user)
        try await bed.poll(try bed.pullRequest(1, title: "Fixes T-1", state: .merged))
        #expect(try await bed.status("T-1") == "Done")
    }

    /// Description of a merged pull request, and where the Task ends up after it was open and after it merged.
    @Test(arguments: [
        ("Fixes WORK-1", "In Progress", "Done"),
        ("Part of WORK-1", "In Progress", "In Progress"),
        ("Relates to WORK-1", "Backlog", "Backlog"),
        ("Skip WORK-1", "Backlog", "Backlog")
    ])
    func theMagicWordDecidesWhatMergingMeans(body: String, opened: String, merged: String) async throws {
        let bed = try await GitHubBed()
        try await bed.poll(try bed.pullRequest(1, body: body))
        #expect(try await bed.status("WORK-1") == opened)
        try await bed.poll(try bed.pullRequest(1, body: body, state: .merged))
        #expect(try await bed.status("WORK-1") == merged)
    }

    @Test func closingAPullRequestWithoutMergingMovesNothing() async throws {
        let bed = try await GitHubBed()
        try await bed.poll(try bed.pullRequest(1, branch: "work-1"))
        try await bed.poll(try bed.pullRequest(1, branch: "work-1", state: .closed))
        #expect(try await bed.status("WORK-1") == "In Progress")
        #expect(try await bed.moves().count == 1)
    }

    /// In a public repository anyone can open a pull request that names a Task.
    @Test func aPullRequestFromOutsideIsShownAndMovesNothing() async throws {
        let bed = try await GitHubBed()
        try await bed.poll(try bed.pullRequest(1, branch: "work-1", state: .merged, by: .other))
        #expect(try await bed.numbers("WORK-1") == [1])
        #expect(try await bed.status("WORK-1") == "Backlog")

        // Nor does it hold up one of a collaborator.
        try await bed.poll(
            try bed.pullRequest(2, branch: "work-2", by: .other),
            try bed.pullRequest(3, branch: "work-2", state: .merged))
        #expect(try await bed.status("WORK-2") == "Done")
    }

    // MARK: Rules

    @Test func aProjectSetsWhatHappensForEachEvent() async throws {
        let bed = try await GitHubBed()
        _ = try await bed.addStatus("In Review")
        try await bed.setRule(.drafted, to: "in progress")
        try await bed.setRule(.opened, to: nil)
        try await bed.setRule(.reviewRequested, to: "In Review")

        try await bed.poll(try bed.pullRequest(1, branch: "work-1", isDraft: true))
        #expect(try await bed.status("WORK-1") == "In Progress")
        try await bed.poll(try bed.pullRequest(1, branch: "work-1"), try bed.pullRequest(2, branch: "work-2"))
        #expect(try await bed.status("WORK-1") == "In Progress")
        #expect(try await bed.status("WORK-2") == "Backlog")
        try await bed.poll(try bed.pullRequest(1, branch: "work-1", isReviewRequested: true))
        #expect(try await bed.status("WORK-1") == "In Review")
        // The review was given: that opens nothing.
        try await bed.setRule(.opened, to: "To Do")
        try await bed.poll(try bed.pullRequest(1, branch: "work-1"))
        #expect(try await bed.status("WORK-1") == "In Review")
    }

    @Test func aRuleOfTheTargetBranchCountsAndTheMostSpecificOneWins() async throws {
        let bed = try await GitHubBed()
        for name in ["Merged", "Release", "Beta"] { _ = try await bed.addStatus(name) }
        try await bed.setRule(.merged, on: "dev*", to: "Merged")
        try await bed.setRule(.merged, on: "release/*", to: "Release")
        try await bed.setRule(.merged, on: "release/*-beta", to: "Beta")
        try await bed.setRule(.merged, on: "release/1-beta", to: nil)
        for (branch, status) in [
            ("develop", "Merged"), ("release/2", "Release"), ("release/2-beta", "Beta"), ("release/1-beta", "Backlog"),
            ("main", "Done")
        ] {
            try await bed.move("WORK-1", to: "Backlog")
            let number = branch.count
            try await bed.poll(try bed.pullRequest(number, branch: "work-1", state: .merged, into: branch))
            #expect(try await bed.status("WORK-1") == status, "\(branch)")
        }
    }

    /// The way of this repository: into develop first, and with a release into main.
    @Test func aSecondPullRequestIntoAnotherBranchMovesTheTaskOn() async throws {
        let bed = try await GitHubBed()
        _ = try await bed.addStatus("Merged")
        try await bed.setRule(.merged, on: "develop", to: "Merged")
        try await bed.setRule(.opened, on: "main", to: nil)
        let feature = try bed.pullRequest(1, branch: "work-1", state: .merged)
        try await bed.poll(feature)
        #expect(try await bed.status("WORK-1") == "Merged")
        try await bed.poll(feature, try bed.pullRequest(2, body: "Closes WORK-1", into: "main"))
        #expect(try await bed.status("WORK-1") == "Merged")
        try await bed.poll(feature, try bed.pullRequest(2, body: "Closes WORK-1", state: .merged, into: "main"))
        #expect(try await bed.status("WORK-1") == "Done")
    }

    @Test func aPullRequestThatIsReadyForMergeMovesTheTaskOnceWhereARuleAsksForThat() async throws {
        let bed = try await GitHubBed()
        _ = try await bed.addStatus("Ready")
        var pullRequest = try bed.pullRequest(1, branch: "work-1", minute: 1)
        pullRequest.mergeState = .clean
        await bed.set(pullRequest)
        try await bed.poll()
        try await bed.poll()
        // Without a rule GitHub is not asked.
        #expect(await bed.gitHub.requestCount == 2)
        #expect(try await bed.links("WORK-1").first?.state.known == .open)

        try await bed.setRule(.readyForMerge, to: "Ready")
        try await bed.poll()
        #expect(try await bed.links("WORK-1").first?.state.known == .readyForMerge)
        #expect(try await bed.status("WORK-1") == "Ready")
        // The checks run again after a push, while the user already did something else.
        try await bed.move("WORK-1", to: "In Progress")
        for state in [GitHubMergeState.unstable, .clean] {
            pullRequest.mergeState = state
            await bed.set(pullRequest)
            try await bed.poll()
            #expect(try await bed.links("WORK-1").first?.state.known == (state == .clean ? .readyForMerge : .open))
            #expect(try await bed.status("WORK-1") == "In Progress")
        }
    }

    // MARK: The Status of a rule

    @Test func aRuleWhoseStatusIsDeletedLeadsToTheFirstOneOfItsCategory() async throws {
        let bed = try await GitHubBed()
        let review = try await bed.addStatus("In Review")
        try await bed.setRule(.opened, to: "In Review")
        _ = try await bed.commands.execute(DeleteStatus(statusID: review.id), as: .user)
        let rules = try await bed.commands.execute(ListStatusRules(projectKey: "WORK"), as: .user)
        #expect(rules.first?[.opened]?.status?.name == "In Progress")
        try await bed.poll(try bed.pullRequest(1, branch: "work-1"))
        #expect(try await bed.status("WORK-1") == "In Progress")

        // The rule was left alone, so bringing the Status back is enough.
        let deletion = try #require(try await bed.log().first { $0.commandName == "delete_status" })
        try await bed.commands.execute(UndoChange(entryID: deletion.id), as: .user)
        try await bed.poll(try bed.pullRequest(2, branch: "work-2"))
        #expect(try await bed.status("WORK-2") == "In Review")
    }

    @Test func aTaskInAnotherProjectFollowsItsRulesFromThenOn() async throws {
        let bed = try await GitHubBed()
        _ = try await bed.commands.execute(CreateProject(name: "Other", key: "OTH"), as: .user)
        _ = try await bed.commands.execute(
            CreateStatus(name: "Shipped", category: .completed, projectKey: "OTH"), as: .user)
        _ = try await bed.commands.execute(
            SetStatusRule(projectKey: "OTH", event: .merged, status: "Shipped"), as: .user)
        try await bed.poll(try bed.pullRequest(1, branch: "work-1"))

        _ = try await bed.commands.execute(MoveTaskToProject(task: "WORK-1", projectKey: "OTH"), as: .user)
        try await bed.poll()
        #expect(try await bed.moves().count == 1)
        try await bed.poll(try bed.pullRequest(1, branch: "work-1", state: .merged))
        #expect(try await bed.status("OTH-1") == "Shipped")
    }

    @Test func newsAboutATaskInTrashWaitUntilItIsBack() async throws {
        let bed = try await GitHubBed()
        try await bed.poll(try bed.pullRequest(1, branch: "work-1"))
        let task = try await bed.commands.execute(DeleteTask(task: "WORK-1"), as: .user)
        try await bed.poll(try bed.pullRequest(1, branch: "work-1", state: .merged))
        let entries = try await bed.log().count
        try await bed.poll()
        #expect(try await bed.log().count == entries)

        _ = try await bed.commands.execute(RestoreFromTrash(item: task.id), as: .user)
        #expect(try await bed.status("WORK-1") == "In Progress")
        try await bed.poll()
        #expect(try await bed.status("WORK-1") == "Done")
    }

    @Test func aDuplicateStaysOne() async throws {
        let bed = try await GitHubBed()
        _ = try await bed.commands.execute(
            AddRelation(task: "WORK-1", kind: .duplicateOf, others: ["WORK-2"]), as: .user)
        try await bed.poll(try bed.pullRequest(1, branch: "work-1", state: .merged))
        #expect(try await bed.status("WORK-1") == "Duplicate")
    }

    // MARK: Several pull requests

    @Test func theTaskMovesWhenTheLastPullRequestGetsThere() async throws {
        let bed = try await GitHubBed()
        try await bed.poll(try bed.pullRequest(1, branch: "work-1"), try bed.pullRequest(2, title: "WORK-1"))
        try await bed.poll(
            try bed.pullRequest(1, branch: "work-1", state: .merged), try bed.pullRequest(2, title: "WORK-1"))
        #expect(try await bed.status("WORK-1") == "In Progress")
        try await bed.poll(try bed.pullRequest(2, title: "WORK-1", state: .merged))
        #expect(try await bed.status("WORK-1") == "Done")
    }

    /// The last one does not complete the Task itself, or never merges.
    @Test(arguments: [("Part of WORK-1", GitHubPullRequest.State.merged), ("Fixes WORK-1", .closed)])
    func onePullRequestWaitsForTheOther(body: String, end: GitHubPullRequest.State) async throws {
        let bed = try await GitHubBed()
        let fix = try bed.pullRequest(1, branch: "work-1", state: .merged)
        try await bed.poll(try bed.pullRequest(1, branch: "work-1"), try bed.pullRequest(2, body: body))
        try await bed.poll(fix, try bed.pullRequest(2, body: body))
        #expect(try await bed.status("WORK-1") == "In Progress")
        try await bed.poll(fix, try bed.pullRequest(2, body: body, state: end))
        #expect(try await bed.status("WORK-1") == "Done")
    }

    @Test func anotherOpenPullRequestDoesNotBringTheTaskBackButOneAfterTheMergeDoes() async throws {
        let bed = try await GitHubBed()
        _ = try await bed.addStatus("In Review")
        let first = try bed.pullRequest(1, branch: "work-1")
        try await bed.poll(first)
        try await bed.move("WORK-1", to: "In Review")
        try await bed.poll(first, try bed.pullRequest(2, branch: "work-1"))
        #expect(try await bed.status("WORK-1") == "In Review")
        try await bed.poll(
            try bed.pullRequest(1, branch: "work-1", state: .merged),
            try bed.pullRequest(2, branch: "work-1", state: .merged))
        #expect(try await bed.status("WORK-1") == "Done")
        var third = try bed.pullRequest(3, body: "Part of WORK-1")
        third.createdAt = bed.clock.now
        try await bed.poll(third)
        #expect(try await bed.status("WORK-1") == "In Progress")
        // It was opened after the others were merged, so it does not complete the Task for them.
        third.state = .merged
        try await bed.poll(third)
        #expect(try await bed.status("WORK-1") == "In Progress")
    }

    @Test func aRemovedLinkCountsForNothing() async throws {
        let bed = try await GitHubBed()
        try await bed.poll(try bed.pullRequest(1, branch: "work-1"), try bed.pullRequest(2, branch: "work-1"))
        let wrong = try #require(try await bed.links("WORK-1").first { $0.number == 2 })
        _ = try await bed.commands.execute(RemoveGitHubLink(link: wrong.id), as: .user)
        try await bed.poll(try bed.pullRequest(1, branch: "work-1", state: .merged))
        #expect(try await bed.status("WORK-1") == "Done")
    }

    @Test func manyPullRequestsAreAllLinkedBeforeATaskMoves() async throws {
        let bed = try await GitHubBed()
        // The open one is the oldest, so it is linked last.
        var all = [try bed.pullRequest(1, branch: "work-1")]
        all += try (2...130).map { try bed.pullRequest($0, branch: "work-1", state: .merged, minute: 1) }
        await bed.gitHub.set(all, in: GitHubBed.repository)
        let poller = GitHubPoller(commands: bed.commands, clock: bed.clock) {}
        await poller.poll(after: nil)
        #expect(try await bed.links("WORK-1").count == 130)
        #expect(try await bed.status("WORK-1") == "In Progress")
        #expect(try await bed.moves().count == 1)
    }
}
