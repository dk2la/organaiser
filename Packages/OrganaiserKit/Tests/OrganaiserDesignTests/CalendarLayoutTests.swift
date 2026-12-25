import CoreGraphics
import OrganaiserDesign
import Testing

/// The Calendar's fixed sizes. Mac week grid from the redesign prototype: `.cal` (46 pt hour labels), `.ev`
/// (2 and 4 pt in from the column edges, 3 pt calendar edge), `.panel` (270 pt). iPhone day view: `.phr` (hour lines
/// from 52 pt), `.phone .blk` (blocks from 56 pt), `.phone .nowline` (from 48 pt). iPhone month agenda: `.pev .bar`
/// (4 pt).
struct CalendarLayoutTests {
    @Test func theMacHourLabelColumnIs46AndTheIPhoneOne52() {
        #expect(CalendarLayout.for(.mac).hourLabelWidth == 46)
        #expect(CalendarLayout.for(.iPhone).hourLabelWidth == 52)
    }

    @Test func macEventBlocksSitTwoAndFourPointsInsideTheirDayColumn() {
        let layout = CalendarLayout.for(.mac)

        #expect(layout.eventLeading == 2)
        #expect(layout.eventTrailing == 4)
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
        #expect(CalendarLayout.panelWidth == 270)
    }

    @Test func dayNumbersMatchThePrototypeCircles() {
        // Mac `.dh b` 17, iPhone `.wstrip b` 36; month: Mac as the week, iPhone `.pmc b` 30.
        #expect(CalendarLayout.for(.mac).weekDayNumberDiameter == 17)
        #expect(CalendarLayout.for(.iPhone).weekDayNumberDiameter == 36)
        #expect(CalendarLayout.for(.mac).monthDayNumberDiameter == 17)
        #expect(CalendarLayout.for(.iPhone).monthDayNumberDiameter == 30)
    }
}

/// The place of the button above the iPhone tab bar (prototype `.pcap`) and the room it needs.
struct EntryButtonPlaceTests {
    @Test func itSits16PointsFromTheEdgeAndAboveThe49PointTabBar() {
        #expect(CaptureButtonStyle.floatingEdgeInset == 16)
        #expect(CaptureButtonStyle.floatingBottomPadding == 65)
    }

    @Test func scrollingContentEndsClearOfTheButton() {
        let buttonTop = CaptureButtonStyle.floatingEdgeInset + EntryButtonFace.diameter
        #expect(CaptureButtonStyle.floatingContentClearance > buttonTop)
    }
}
