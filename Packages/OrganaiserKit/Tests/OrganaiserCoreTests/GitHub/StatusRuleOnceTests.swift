import Foundation
@testable import OrganaiserCore
import Testing

/// Each transition is applied once, whatever happens around it.
struct StatusRuleOnceTests {
    @Test func pollingThatFindsNothingWritesNothing() async throws {
        let bed = try await GitHubBed()
        try await bed.poll(try bed.pullRequest(1, branch: "work-1", state: .merged))
        let entries = try await bed.log().count
        let records = try await bed.store.load().count
        for _ in 0..<3 { try await bed.poll() }
        #expect(try await bed.log().count == entries)
        #expect(try await bed.store.load().count == records)
    }

    @Test func aTaskReopenedByHandStaysOpen() async throws {
        let bed = try await GitHubBed()
        let merged = try bed.pullRequest(1, branch: "work-1", state: .merged)
        try await bed.poll(merged)
        try await bed.move("WORK-1", to: "To Do")
        try await bed.poll()
        // Also when somebody comments on the pull request, and after the app was started again.
        try await bed.poll(merged)
        #expect(try await bed.status("WORK-1") == "To Do")
        let restarted = try await GitHubBed(records: try await bed.store.load())
        restarted.clock.advance(by: 3600)
        try await restarted.poll(merged)
        #expect(try await restarted.status("WORK-1") == "To Do")
    }

    @Test func undoingTheMoveBringsTheTaskBackAndItStaysThere() async throws {
        let bed = try await GitHubBed()
        try await bed.poll(try bed.pullRequest(1, branch: "work-1", state: .merged))
        try await bed.undoLast()
        #expect(try await bed.status("WORK-1") == "Backlog")
        try await bed.poll()
        #expect(try await bed.status("WORK-1") == "Backlog")
        // Undoing the undo is up to the user too.
        try await bed.undoLast()
        #expect(try await bed.status("WORK-1") == "Done")
    }

    @Test func eachTaskIsUndoneByItselfAndTheUsersOwnUndoLeavesItAlone() async throws {
        let bed = try await GitHubBed()
        try await bed.move("WORK-3", to: "To Do")
        try await bed.poll(
            try bed.pullRequest(1, branch: "work-1", state: .merged), try bed.pullRequest(2, branch: "work-2"))
        #expect(try await bed.moves().count == 2)
        _ = try await bed.commands.execute(UndoLastChange(), as: .user)
        #expect(try await bed.status("WORK-3") == "Backlog")
        #expect(try await bed.status("WORK-1") == "Done")

        let first = try #require(try await bed.moves().first { $0.summary.contains("WORK-1") })
        try await bed.commands.execute(UndoChange(entryID: first.id), as: .user)
        #expect(try await bed.status("WORK-1") == "Backlog")
        #expect(try await bed.status("WORK-2") == "In Progress")
    }

    @Test func aRefreshByTheUserMovesNoTaskByItself() async throws {
        let bed = try await GitHubBed()
        await bed.set(try bed.pullRequest(1, branch: "work-1"))
        try await bed.refresh(as: .user)
        #expect(try await bed.status("WORK-1") == "Backlog")
        try await bed.commands.applyStatusRules()
        #expect(try await bed.log().first?.actor == .automatic(rule: .gitHub))
        #expect(try await bed.status("WORK-1") == "In Progress")
    }

    // MARK: Breaks

    @Test func afterABreakOnlyTheLatestStateIsApplied() async throws {
        let bed = try await GitHubBed()
        _ = try await bed.addStatus("In Review")
        try await bed.setRule(.reviewRequested, to: "In Review")
        try await bed.poll(try bed.pullRequest(1, branch: "work-1"))
        bed.clock.advance(by: 14 * 24 * 3600)
        // It was reviewed and merged meanwhile, and another one was opened and merged.
        try await bed.poll(
            try bed.pullRequest(1, branch: "work-1", state: .merged),
            try bed.pullRequest(2, branch: "work-2", state: .merged))
        #expect(try await bed.status("WORK-1") == "Done")
        #expect(try await bed.status("WORK-2") == "Done")
        #expect(try await bed.moves().count == 3)
    }

    /// A pull request that was merged now, but not read yet.
    private func mergeUnread(_ bed: GitHubBed) async throws {
        await bed.set(try bed.pullRequest(
            1, branch: "work-1", state: .merged, minute: bed.clock.now.timeIntervalSince1970 / 60 - 30_000_000))
    }

    /// The Mac slept while the user went on with the Task on the iPhone.
    @Test func aMoveByHandAfterTheMergeDoesNotKeepTheTaskOpen() async throws {
        let bed = try await GitHubBed()
        try await bed.poll(try bed.pullRequest(1, branch: "work-1"))
        _ = try await bed.addStatus("In Review")
        try await mergeUnread(bed)
        try await bed.move("WORK-1", to: "In Review")
        try await bed.poll()
        #expect(try await bed.links("WORK-1").first?.state.known == .merged)
        #expect(try await bed.status("WORK-1") == "Done")
    }

    @Test func aTaskReopenedAfterTheMergeStaysOpenAlsoWhenTheMergeIsReadLater() async throws {
        let bed = try await GitHubBed()
        try await bed.poll(try bed.pullRequest(1, branch: "work-1"))
        try await mergeUnread(bed)
        try await bed.move("WORK-1", to: "Done")
        try await bed.move("WORK-1", to: "To Do")
        for _ in 0..<2 {
            try await bed.poll()
            #expect(try await bed.status("WORK-1") == "To Do")
        }
    }

    /// Closing it otherwise is a decision about the Task, unlike moving it on.
    @Test(arguments: [("Canceled", StatusCategory.canceled), ("Shipped", .completed)])
    func aTaskClosedByHandAfterTheMergeStaysAsItWasClosed(status: String, category: StatusCategory) async throws {
        let bed = try await GitHubBed()
        if category == .completed { _ = try await bed.addStatus(status, in: category) }
        try await bed.poll(try bed.pullRequest(1, branch: "work-1"))
        try await mergeUnread(bed)
        try await bed.move("WORK-1", to: status)
        for _ in 0..<2 {
            try await bed.poll()
            #expect(try await bed.status("WORK-1") == status)
        }
    }

    /// The rule completes nothing here, so it must not bring back a Task that was moved on.
    @Test func aMergeThatLeadsToAnOpenStatusGivesWayToEveryLaterMove() async throws {
        let bed = try await GitHubBed()
        for name in ["Staging", "Verified"] { _ = try await bed.addStatus(name) }
        try await bed.setRule(.merged, to: "Staging")
        try await bed.poll(try bed.pullRequest(1, branch: "work-1"))
        try await mergeUnread(bed)
        for name in ["Staging", "Verified"] { try await bed.move("WORK-1", to: name) }
        for _ in 0..<2 {
            try await bed.poll()
            #expect(try await bed.status("WORK-1") == "Verified")
        }
    }

    @Test func aTaskReopenedBeforeTheMergeIsCompleted() async throws {
        let bed = try await GitHubBed()
        try await bed.poll(try bed.pullRequest(1, branch: "work-1"))
        try await bed.move("WORK-1", to: "Done")
        try await bed.move("WORK-1", to: "To Do")
        bed.clock.advance(by: 60)
        try await mergeUnread(bed)
        try await bed.poll()
        #expect(try await bed.status("WORK-1") == "Done")
    }

    /// Only a merge completes a Task whatever the user did meanwhile.
    @Test func aMoveByHandAfterThePullRequestOpenedStays() async throws {
        let bed = try await GitHubBed()
        await bed.set(try bed.pullRequest(1, branch: "work-1"))
        try await bed.move("WORK-1", to: "To Do")
        try await bed.poll()
        #expect(try await bed.status("WORK-1") == "To Do")
    }

    @Test func whatHappenedBeforeConnectingMovesNothing() async throws {
        let bed = try await GitHubBed(connected: false)
        await bed.set(
            try bed.pullRequest(1, branch: "work-1", state: .merged), try bed.pullRequest(2, branch: "work-2"))
        bed.clock.advance(by: 3600)
        _ = try await bed.commands.execute(
            ConnectRepository(projectKey: "WORK", repository: "dk2la/organaiser"), as: .user)
        try await bed.poll()
        #expect(try await bed.numbers("WORK-1") == [1])
        #expect(try await bed.moves().isEmpty)
        // What happens from now on counts.
        try await bed.poll(try bed.pullRequest(2, branch: "work-2", state: .merged))
        #expect(try await bed.status("WORK-2") == "Done")
    }

    @Test func aPullRequestFromBeforeTheTaskCannotHaveMeantIt() async throws {
        let bed = try await GitHubBed()
        try await bed.poll(try bed.pullRequest(1, branch: "work-4", state: .merged))
        bed.clock.advance(by: 60)
        _ = try await bed.commands.execute(CreateTask(title: "Four", projectKey: "WORK"), as: .user)
        try await bed.poll()
        #expect(try await bed.numbers("WORK-4") == [1])
        #expect(try await bed.status("WORK-4") == "Backlog")
    }

    // MARK: Two Macs

    private func deliver(_ source: GitHubBed, to target: GitHubBed) async throws {
        let records = await source.store.recordsToUpload()
        var updates = await target.commands.updates().makeAsyncIterator()
        await target.store.receiveRemote(records.map { .save($0) })
        _ = await updates.next()
    }

    private func twoMacs() async throws -> (GitHubBed, GitHubBed) {
        let one = try await GitHubBed()
        let two = try await GitHubBed(records: await one.store.recordsToUpload())
        _ = try await two.links("WORK-1")
        return (one, two)
    }

    @Test func twoMacsThatPollAtTheSameMomentMakeOneChange() async throws {
        let (one, two) = try await twoMacs()
        for mac in [one, two] { try await mac.poll(try mac.pullRequest(1, branch: "work-1", state: .merged)) }
        // Each has what the other one did not know yet.
        let first = await one.store.recordsToUpload()
        try await deliver(two, to: one)
        var updates = await two.commands.updates().makeAsyncIterator()
        await two.store.receiveRemote(first.map { .save($0) })
        _ = await updates.next()

        for mac in [one, two] {
            #expect(try await mac.status("WORK-1") == "Done")
            #expect(try await mac.moves().count == 1)
        }
        try await one.move("WORK-1", to: "To Do")
        try await one.poll()
        try await deliver(one, to: two)
        try await two.poll()
        for mac in [one, two] { #expect(try await mac.status("WORK-1") == "To Do") }
    }

    /// One Mac linked the merged pull request and did not get to move the Task, and its link arrives after the other
    /// Mac moved the Task and the user reopened it.
    @Test func aLinkFromAMacThatWasBehindDoesNotApplyTheTransitionAgain() async throws {
        let (one, two) = try await twoMacs()
        await two.set(try two.pullRequest(1, branch: "work-1", state: .merged, minute: 1))
        try await two.refresh()
        let behind = try #require(try await two.store.load().first { $0.id.kind == .gitHubLink })
        await one.set(try one.pullRequest(1, branch: "work-1", state: .merged, minute: 1))
        try await one.poll()
        try await one.move("WORK-1", to: "To Do")

        var updates = await one.commands.updates().makeAsyncIterator()
        await one.store.receiveRemote([.save(behind)])
        _ = await updates.next()
        try await one.poll()

        #expect(try await one.status("WORK-1") == "To Do")
        // What it knows goes back to the other devices.
        let link = try #require(try await one.store.load().compactMap(\.gitHubLink).first)
        #expect(link.appliedState?.known == .merged)
    }

    @Test func aMacFetchesFromICloudBeforeItMovesATaskAndOnlyThen() async throws {
        let bed = try await GitHubBed()
        let syncs = Counter()
        await bed.set(try bed.pullRequest(1, branch: "work-1"))
        try await bed.refresh()
        try await bed.commands.applyStatusRules { await syncs.add() }
        try await bed.commands.applyStatusRules { await syncs.add() }
        #expect(await syncs.number == 1)
    }
}
