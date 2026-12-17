import OrganaiserCore
import Testing

struct AreaTests {
    @Test func theAppHasCalendarTrackerNotesActivityLogAndTrashInThatOrder() {
        #expect(Area.allCases.map(\.title) == ["Calendar", "Tracker", "Notes", "Activity log", "Trash"])
    }

    @Test func everyAreaHasASystemImage() {
        for area in Area.allCases {
            #expect(!area.systemImage.isEmpty)
        }
    }
}
