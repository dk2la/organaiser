import CoreGraphics

/// The Calendar's fixed sizes per platform. The Mac ones are from the redesign prototype (`.cal`, `.dh`, `.hr`, `.ev`,
/// `.panel`); the iPhone day and month views keep theirs (`.phr`, `.phone .blk`, `.wstrip`, `.pmc`).
/// Plain data; `CalendarTimeline` holds the hour heights.
public struct CalendarLayout: Hashable, Sendable {
    /// The hour label column: Mac `.cal` 46 pt; iPhone `.phr` lines start at 52 pt.
    public var hourLabelWidth: CGFloat
    /// The space between an hour label and its line or column.
    public var hourLabelGap: CGFloat
    /// How far an hour label is lifted so it centers on its hour line.
    public var hourLabelLift: CGFloat
    /// Where timed Event blocks start in their column: Mac `.ev` 2 pt, iPhone `.phone .blk` 56 pt.
    public var eventLeading: CGFloat
    /// The room after the last lane: Mac `.ev` 4 pt, iPhone none (the timeline has its own margin).
    public var eventTrailing: CGFloat
    /// The gap between overlapping lanes, and below each Event block.
    public var eventGap: CGFloat
    /// The shortest a timed Event block gets.
    public var minEventHeight: CGFloat
    /// An all-day Event block's height.
    public var allDayEventHeight: CGFloat
    /// Where the now line starts: across the Mac day column, from 48 pt on the iPhone (`.phone .nowline`).
    public var nowLineLeading: CGFloat
    /// The height of the mark of today above the week grid (Mac `.dh b`), the day number circle in the iPhone week
    /// strip (`.wstrip b`).
    public var weekDayNumberDiameter: CGFloat
    /// The space between a weekday letter and its day number in the iPhone week strip (`.wstrip div`).
    public var weekStripGap: CGFloat
    /// The day number in a month cell: the Mac mark as in the week, the iPhone circle `.pmc b`.
    public var monthDayNumberDiameter: CGFloat
    /// The calendar dot of an Event in a month cell: Mac `.mev` rows, iPhone `.pdots`.
    public var monthDotDiameter: CGFloat
    /// One Event row in a Mac month cell.
    public var monthEventRowHeight: CGFloat
    /// The shortest a month cell gets (iPhone `.pmc` 50 pt).
    public var monthCellMinHeight: CGFloat

    /// The width of a timed Event's calendar edge (prototype `.ev` border-left).
    public static let eventEdgeWidth: CGFloat = 3
    /// The width of an Event's calendar bar in the iPhone month agenda (prototype `.pev .bar`).
    public static let agendaBarWidth: CGFloat = 4
    /// The panel of an Event beside the Mac's grid (`.panel`).
    public static let panelWidth: CGFloat = 270
    /// The narrowest a day of the Mac's week gets before the grid scrolls sideways.
    public static let minDayWidth: CGFloat = 84
    /// The hour at the top of the grid when it opens.
    public static let firstShownHour = 8
    /// The now line's thickness.
    public static let nowLineThickness: CGFloat = 2

    public static func `for`(_ platform: DesignPlatform) -> CalendarLayout {
        switch platform {
        case .mac:
            CalendarLayout(
                hourLabelWidth: 46, hourLabelGap: 7, hourLabelLift: 8,
                eventLeading: 2, eventTrailing: 4, eventGap: Spacing.tiny, minEventHeight: 18,
                allDayEventHeight: 22, nowLineLeading: 0,
                weekDayNumberDiameter: 17, weekStripGap: 3,
                monthDayNumberDiameter: 17, monthDotDiameter: 7, monthEventRowHeight: 18, monthCellMinHeight: 0
            )
        case .iPhone:
            CalendarLayout(
                hourLabelWidth: 52, hourLabelGap: Spacing.small, hourLabelLift: 7,
                eventLeading: 56, eventTrailing: 0, eventGap: Spacing.tiny, minEventHeight: 24,
                allDayEventHeight: 28, nowLineLeading: 48,
                weekDayNumberDiameter: 36, weekStripGap: 3,
                monthDayNumberDiameter: 30, monthDotDiameter: 5, monthEventRowHeight: 15, monthCellMinHeight: 50
            )
        }
    }

    /// The width of one lane when `laneCount` Events overlap in a column `columnWidth` wide.
    private func laneWidth(laneCount: Int, columnWidth: CGFloat) -> CGFloat {
        (columnWidth - eventLeading - eventTrailing) / CGFloat(max(laneCount, 1))
    }

    /// Where the Event in `lane` starts.
    public func eventX(lane: Int, laneCount: Int, columnWidth: CGFloat) -> CGFloat {
        eventLeading + laneWidth(laneCount: laneCount, columnWidth: columnWidth) * CGFloat(lane)
    }

    /// An Event block's width: its lane less the gap to the next one.
    public func eventWidth(laneCount: Int, columnWidth: CGFloat) -> CGFloat {
        max(laneWidth(laneCount: laneCount, columnWidth: columnWidth) - eventGap, 0)
    }

    /// An Event block's height for the `span` its times cover: less the gap below, at least the minimum.
    public func eventHeight(spanning span: CGFloat) -> CGFloat {
        max(span - eventGap, minEventHeight)
    }
}
