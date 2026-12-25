import OrganaiserCore
import OrganaiserDesign
import Testing

struct PullRequestMarkTests {
    @Test func everyStateSaysWhatItIs() {
        #expect(PullRequestMark(.merged).name == "Merged")
        #expect(PullRequestMark(.merged).color == .trackerLabelPurple)
        #expect(PullRequestMark(.reviewRequested).name == "Review requested")
    }

    @Test func whatIsOverCanBeToldFromWhatIsOpenWithoutColor() {
        let states: [GitHubLink.State] = [.open, .reviewRequested, .readyForMerge, .draft]
        let open = Set(states.map { PullRequestMark($0).symbol })
        #expect(!open.contains(PullRequestMark(.merged).symbol))
        #expect(!open.contains(PullRequestMark(.closed).symbol))
        #expect(PullRequestMark(.merged).symbol != PullRequestMark(.closed).symbol)
    }

    @Test func aStateOfALaterVersionShowsAsOpen() {
        #expect(PullRequestMark(nil) == PullRequestMark(.open))
    }
}
