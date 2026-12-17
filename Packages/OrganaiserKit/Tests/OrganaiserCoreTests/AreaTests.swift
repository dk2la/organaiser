import OrganaiserCore
import Testing

struct AreaTests {
    @Test func theAppHasCalendarTrackerNotesAndActivityLogInThatOrder() {
        #expect(Area.allCases.map(\.title) == ["Calendar", "Tracker", "Notes", "Activity log"])
    }

    @Test func everyAreaHasASystemImage() {
        for area in Area.allCases {
            #expect(!area.systemImage.isEmpty)
        }
    }
}
