import OrganaiserCore
import OrganaiserDesign
import Testing

struct IssueMarkTests {
    @Test func everyStateHasAShapeOfItsOwn() {
        #expect(Set(GitHubIssueLink.State.allCases.map { IssueMark($0).symbol }).count == 3)
        #expect(IssueMark(.open).color == .trackerLabelGreen)
        #expect(IssueMark(.completed).color == .trackerLabelPurple)
        #expect(IssueMark(.notPlanned).name == "Closed as not planned")
    }

    @Test func aStateFromALaterVersionShowsAsOpen() {
        #expect(IssueMark(nil) == IssueMark(.open))
    }
}
