import CoreGraphics
import Foundation

/// The vertical geometry of a day column (Mac week view, iPhone day view): where a time sits and where
/// the now line goes. Times sit at their clock time, so a daylight-saving day keeps its hour lines.
public struct CalendarTimeline: Sendable {
    /// One hour in the Mac week view (prototype `.hours div`: 36 px).
    public static let macHourHeight: CGFloat = 36
    /// One hour in the iPhone day view (prototype `PHPX`: 48 px).
    public static let iPhoneHourHeight: CGFloat = 48

    public var hourHeight: CGFloat
    public var calendar: Calendar

    public init(hourHeight: CGFloat, calendar: Calendar = .current) {
        self.hourHeight = hourHeight
        self.calendar = calendar
    }

    /// The height of a whole day.
    public var dayHeight: CGFloat { hourHeight * 24 }

    /// The offset from the top of the day starting at `dayStart`; times before or after it sit at its edges.
    public func offset(of date: Date, onDayStarting dayStart: Date) -> CGFloat {
        if date <= dayStart { return 0 }
        guard calendar.isDate(date, inSameDayAs: dayStart) else { return dayHeight }
        let time = calendar.dateComponents([.hour, .minute, .second], from: date)
        let minutes = Double(time.hour ?? 0) * 60 + Double(time.minute ?? 0) + Double(time.second ?? 0) / 60
        return CGFloat(minutes / 60) * hourHeight
    }

    /// Where the now line goes in the day starting at `dayStart`, or nil when `now` is on another day.
    public func nowLineOffset(now: Date, onDayStarting dayStart: Date) -> CGFloat? {
        guard calendar.isDate(now, inSameDayAs: dayStart) else { return nil }
        return offset(of: now, onDayStarting: dayStart)
    }
}
