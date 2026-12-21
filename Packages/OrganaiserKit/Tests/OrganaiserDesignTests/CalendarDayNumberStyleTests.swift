import OrganaiserDesign
import Testing

/// How a day's number is marked in the week header, the month grid and the iPhone week strip:
/// today in red, the selected day filled, days outside the month dimmed (prototype `.today`, `.sel`, `.out`).
struct CalendarDayNumberStyleTests {
    @Test func onTheMacTodayIsARedCircle() {
        let style = CalendarDayNumberStyle(isToday: true, isInMonth: true, platform: .mac)
        #expect(style == CalendarDayNumberStyle(text: .onToday, circle: .today, isEmphasized: true))
    }

    @Test func onTheMacTodayStaysARedCircleOutsideTheMonth() {
        let style = CalendarDayNumberStyle(isToday: true, isInMonth: false, platform: .mac)
        #expect(style.circle == .today)
    }

    @Test(arguments: DesignPlatform.allCases)
    func aDayOutsideTheMonthIsDimmed(platform: DesignPlatform) {
        let style = CalendarDayNumberStyle(isToday: false, isInMonth: false, platform: platform)
        #expect(style == CalendarDayNumberStyle(text: .textQuaternary, circle: nil, isEmphasized: false))
    }

    @Test(arguments: DesignPlatform.allCases)
    func aPlainDayIsPrimaryText(platform: DesignPlatform) {
        let style = CalendarDayNumberStyle(isToday: false, isInMonth: true, platform: platform)
        #expect(style == CalendarDayNumberStyle(text: .text, circle: nil, isEmphasized: false))
    }

    @Test func onTheIPhoneTodayIsRedTextUntilSelected() {
        let style = CalendarDayNumberStyle(isToday: true, isSelected: false, isInMonth: true, platform: .iPhone)
        #expect(style == CalendarDayNumberStyle(text: .today, circle: nil, isEmphasized: true))
    }

    @Test func onTheIPhoneSelectedTodayIsARedCircle() {
        let style = CalendarDayNumberStyle(isToday: true, isSelected: true, isInMonth: true, platform: .iPhone)
        #expect(style == CalendarDayNumberStyle(text: .onToday, circle: .today, isEmphasized: true))
    }

    @Test func onTheIPhoneASelectedDayIsFilledWithTheTextColor() {
        let style = CalendarDayNumberStyle(isToday: false, isSelected: true, isInMonth: false, platform: .iPhone)
        #expect(style == CalendarDayNumberStyle(text: .background, circle: .text, isEmphasized: true))
    }
}
