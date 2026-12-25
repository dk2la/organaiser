import CoreGraphics
import OrganaiserDesign
import Testing

/// The Calendar's fixed sizes, from the prototype. Mac week grid: `.grid` (48 pt hour labels), `.blk`
/// (3 pt in from the column edges, 3 pt calendar edge). iPhone day view: `.phr` (hour lines from 52 pt),
/// `.phone .blk` (blocks from 56 pt), `.phone .nowline` (from 48 pt). iPhone month agenda: `.pev .bar` (4 pt).
struct CalendarLayoutTests {
    @Test func theMacHourLabelColumnIs48AndTheIPhoneOne52() {
        #expect(CalendarLayout.for(.mac).hourLabelWidth == 48)
        #expect(CalendarLayout.for(.iPhone).hourLabelWidth == 52)
    }

    @Test func macEventBlocksSitThreePointsInsideTheirDayColumn() {
        let layout = CalendarLayout.for(.mac)

        #expect(layout.eventLeading == 3)
        #expect(layout.eventTrailing == 3)
        #expect(layout.nowLineLeading == 0)
    }

    @Test func iPhoneEventBlocksStartPastTheHourLabelsAndTheNowLineJustBefore() {
        let layout = CalendarLayout.for(.iPhone)

        #expect(layout.eventLeading == 56)
        #expect(layout.eventTrailing == 0)
        #expect(layout.nowLineLeading == 48)
    }

    @Test(arguments: DesignPlatform.allCases)
    func overlappingEventsShareTheColumnWithAGapBetweenLanes(platform: DesignPlatform) {
        let layout = CalendarLayout.for(platform)
        let column: CGFloat = 206
        let lane = (column - layout.eventLeading - layout.eventTrailing) / 2

        #expect(layout.eventX(lane: 0, laneCount: 2, columnWidth: column) == layout.eventLeading)
        #expect(layout.eventX(lane: 1, laneCount: 2, columnWidth: column) == layout.eventLeading + lane)
        #expect(layout.eventWidth(laneCount: 2, columnWidth: column) == lane - 2)
        #expect(layout.eventWidth(laneCount: 1, columnWidth: 0) == 0)
    }

    @Test func eventBlocksKeepAMinimumHeightAndAGapBelow() {
        #expect(CalendarLayout.for(.mac).eventHeight(spanning: 36) == 34)
        #expect(CalendarLayout.for(.mac).eventHeight(spanning: 9) == 18)
        #expect(CalendarLayout.for(.iPhone).eventHeight(spanning: 12) == 24)
    }

    @Test func theTimedEventEdgeIs3AndTheAgendaBar4() {
        #expect(CalendarLayout.eventEdgeWidth == 3)
        #expect(CalendarLayout.agendaBarWidth == 4)
    }

    @Test func dayNumbersMatchThePrototypeCircles() {
        // Mac `.calhead b.today` 28, iPhone `.wstrip b` 36; month: Mac 22, iPhone `.pmc b` 30.
        #expect(CalendarLayout.for(.mac).weekDayNumberDiameter == 28)
        #expect(CalendarLayout.for(.iPhone).weekDayNumberDiameter == 36)
        #expect(CalendarLayout.for(.mac).monthDayNumberDiameter == 22)
        #expect(CalendarLayout.for(.iPhone).monthDayNumberDiameter == 30)
    }
}

/// The floating Capture button above the iPhone tab bar (prototype `.pcap`) and the room it needs.
struct FloatingCaptureButtonTests {
    @Test func itSits16PointsFromTheEdgeAndAboveThe49PointTabBar() {
        #expect(CaptureButtonStyle.floatingEdgeInset == 16)
        #expect(CaptureButtonStyle.floatingBottomPadding == 65)
    }

    @Test func scrollingContentEndsClearOfTheButton() {
        let buttonTop = CaptureButtonStyle.floatingEdgeInset + 50
        #expect(CaptureButtonStyle.floatingContentClearance > buttonTop)
    }
}
