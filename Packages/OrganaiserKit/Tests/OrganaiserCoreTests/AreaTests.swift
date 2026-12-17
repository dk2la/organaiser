import OrganaiserCore
import Testing

struct AreaTests {
    @Test func theAppHasCalendarTrackerNotesCaptureAndActivityLogInThatOrder() {
        #expect(Area.allCases.map(\.title) == ["Calendar", "Tracker", "Notes", "Capture", "Activity log"])
    }

    @Test func everyAreaHasASystemImage() {
        for area in Area.allCases {
            #expect(!area.systemImage.isEmpty)
        }
    }
}
