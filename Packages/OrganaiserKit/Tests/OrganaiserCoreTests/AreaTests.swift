import OrganaiserCore
import Testing

struct AreaTests {
    @Test func theAppHasCalendarTrackerAndNotesInThatOrder() {
        #expect(Area.allCases.map(\.title) == ["Calendar", "Tracker", "Notes"])
    }

    @Test func everyAreaHasASystemImage() {
        for area in Area.allCases {
            #expect(!area.systemImage.isEmpty)
        }
    }
}
