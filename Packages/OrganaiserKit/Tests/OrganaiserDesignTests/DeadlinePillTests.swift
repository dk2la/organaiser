import OrganaiserCore
import OrganaiserDesign
import Testing

/// The Deadline pill against an injected "today" (Mon 14 Dec 2026): overdue is red, due soon (today up to
/// two days ahead) is orange, later is neutral, no Deadline shows no pill.
struct DeadlinePillTests {
    @Test(arguments: [
        (-3, DeadlineState.overdue),
        (-1, .overdue),
        (0, .dueSoon),
        (1, .dueSoon),
        (2, .dueSoon),
        (3, .later),
        (30, .later)
    ])
    func stateAgainstToday(offset: Int, expected: DeadlineState) {
        let state = DeadlineState(deadline: Fixtures.day(offset), today: Fixtures.today, isClosed: false)

        #expect(state == expected)
    }

    @Test func noDeadlineHasNoState() {
        #expect(DeadlineState(deadline: nil, today: Fixtures.today, isClosed: false) == nil)
    }

    @Test(arguments: [
        (-1, PillStyle.overdue, "Overdue · Sun, Dec 13"),
        (0, .dueSoon, "Deadline Today"),
        (1, .dueSoon, "Deadline Tomorrow"),
        (2, .dueSoon, "Deadline Wed, Dec 16"),
        (3, .neutral, "Deadline Thu, Dec 17")
    ])
    func pillAgainstToday(offset: Int, style: PillStyle, text: String) throws {
        let pill = try #require(PillContent.deadline(Fixtures.day(offset), isClosed: false, on: Fixtures.calendarDay))

        #expect(pill.style == style)
        #expect(pill.text == text)
    }

    @Test func noDeadlineShowsNoPill() {
        #expect(PillContent.deadline(nil, isClosed: false, on: Fixtures.calendarDay) == nil)
    }

    @Test func aDoneTaskPastItsDeadlineIsNotMarked() throws {
        let pill = try #require(PillContent.deadline(Fixtures.day(-1), isClosed: true, on: Fixtures.calendarDay))

        #expect(pill.style == .neutral)
        #expect(pill.text == "Deadline Sun, Dec 13")
    }

    @Test func overdueIsTheRedPillAndDueSoonTheOrangePill() {
        #expect(PillStyle.overdue.background == .pillOverdueBackground)
        #expect(PillStyle.overdue.text == .pillOverdueText)
        #expect(PillStyle.dueSoon.background == .pillDueSoonBackground)
        #expect(PillStyle.dueSoon.text == .pillDueSoonText)
    }
}
