import Foundation
import OrganaiserCore
import Testing

/// When the Mac asks GitHub again.
struct GitHubPollingScheduleTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let repository = GitHubRepository(owner: "dk2la", name: "organaiser")

    @Test func theFirstPollIsDueAtOnceAndTheNextAMinuteLater() {
        var schedule = GitHubPollingSchedule()
        #expect(schedule.isDue(at: start))

        schedule.pollSucceeded(at: start)

        #expect(!schedule.isDue(at: start + 59))
        #expect(schedule.isDue(at: start + 60))
        #expect(schedule.isDue(at: start + 8 * 3600), "due at once after the Mac slept")
    }

    @Test func repeatedErrorsSlowItDownToHalfAnHour() {
        var schedule = GitHubPollingSchedule()
        let waits = (1...7).map { _ in
            schedule.pollFailed(with: GitHubError.unreachable, at: start)
            return schedule.nextPoll?.timeIntervalSince(start)
        }

        #expect(waits == [120, 240, 480, 960, 1800, 1800, 1800])
    }

    @Test func oneSuccessBringsItBackToNormal() {
        var schedule = GitHubPollingSchedule()
        for _ in 1...4 { schedule.pollFailed(with: GitHubError.http(status: 502, message: nil), at: start) }

        schedule.pollSucceeded(at: start)

        #expect(schedule.nextPoll == start + 60)
        schedule.pollFailed(with: GitHubError.unreachable, at: start)
        #expect(schedule.nextPoll == start + 120)
    }

    @Test func aRateLimitIsWaitedOutEvenWhenItIsLong() {
        var schedule = GitHubPollingSchedule()

        schedule.pollFailed(with: GitHubError.rateLimited(.primary, retryAt: start + 3000), at: start)

        #expect(schedule.nextPoll == start + 3000)
    }

    @Test func aRepeatedShortRateLimitStillSlowsItDown() {
        var schedule = GitHubPollingSchedule()
        for _ in 1...3 {
            schedule.pollFailed(with: GitHubError.rateLimited(.secondary, retryAt: start + 60), at: start)
        }

        #expect(schedule.nextPoll == start + 480)
    }

    @Test func anErrorOnlyTheUserCanFixIsRarelyTriedAgain() {
        let errors: [GitHubError] = [
            .missingToken, .tokenRejected, .insufficientAccess(permissions: nil, message: nil),
            .repositoryNotFound(repository)
        ]
        for error in errors {
            var schedule = GitHubPollingSchedule()
            schedule.pollFailed(with: error, at: start)
            #expect(schedule.nextPoll == start + 1800, "\(error)")
        }
    }

    @Test func aNewTokenIsTriedAtOnce() {
        var schedule = GitHubPollingSchedule()
        schedule.pollFailed(with: GitHubError.tokenRejected, at: start)

        schedule.pollSoon()

        #expect(schedule.isDue(at: start))
        schedule.pollFailed(with: GitHubError.unreachable, at: start)
        #expect(schedule.nextPoll == start + 120)
    }

    @Test func askingToPollSoonDoesNotBreakARateLimit() {
        var schedule = GitHubPollingSchedule()
        schedule.pollFailed(with: GitHubError.rateLimited(.secondary, retryAt: start + 300), at: start)

        schedule.pollSoon()

        #expect(!schedule.isDue(at: start + 299))
        #expect(schedule.isDue(at: start + 300))
    }
}
