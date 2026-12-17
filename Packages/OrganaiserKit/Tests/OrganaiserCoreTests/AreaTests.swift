import OrganaiserCore
import Testing

struct AreaTests {
    @Test func theAppHasCalendarTrackerNotesCaptureActivityLogAndTrashInThatOrder() {
        #expect(Area.allCases.map(\.title) == ["Calendar", "Tracker", "Notes", "Capture", "Activity log", "Trash"])
    }

    @Test func everyAreaHasASystemImage() {
        for area in Area.allCases {
            #expect(!area.systemImage.isEmpty)
        }
    }

    @Test func theIPhoneTabBarHasAtMostFiveItemsSoNothingHidesUnderTheSystemMore() {
        // The Areas with their own tab, plus one "More" tab for the rest and the settings.
        #expect(Area.iPhoneTabs.map(\.title) == ["Calendar", "Tracker", "Notes", "Capture"])
        #expect(Area.iPhoneTabs.count + 1 <= 5)
        #expect(Area.iPhoneMore.map(\.title) == ["Activity log", "Trash"])
    }
}
