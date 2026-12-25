import Foundation

/// An Event that is being made in the grid: a block that gets its title before it is created.
public struct NewEvent: Hashable, Sendable {
    public internal(set) var start: Date
    public internal(set) var end: Date
    public var title = ""
    /// While the block still follows the pointer; the title comes after.
    public internal(set) var isDragged = false

    /// The block as an Event, to lay it out among the others.
    var event: Event {
        Event(ref: Self.ref, calendarID: "", title: title, start: start, end: end)
    }

    /// Stands for the block among the Events of a day.
    public static let ref = EventRef(eventID: "new")

    static let step = 15
    private static let minutesPerDay = 24 * 60

    /// The minutes of the day a block takes that is dragged from one height of the grid to another, in steps of 15
    /// minutes. It takes the quarter where the drag began, whichever way it goes.
    static func minutes(from first: Double, to last: Double) -> Range<Int> {
        let anchor = min(rounded(first), minutesPerDay - step)
        let end = rounded(last)
        return min(anchor, end)..<max(anchor + step, end)
    }

    /// An hour from the start of `minutes`, or what is left of the day.
    static func hour(from start: Int) -> Range<Int> {
        start..<min(start + 60, minutesPerDay)
    }

    private static func rounded(_ minute: Double) -> Int {
        min(max(Int((minute / Double(step)).rounded()) * step, 0), minutesPerDay)
    }

    /// The start of a new Event on the day of `date`: the next full hour if that is today, otherwise 9:00.
    public static func start(on date: Date, now: Date, in timeZone: TimeZone) -> Date {
        let day = Day(containing: date, in: timeZone)
        guard day == Day(containing: now, in: timeZone) else { return day.date(atMinute: 9 * 60, in: timeZone) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return day.date(atMinute: min(calendar.component(.hour, from: now) + 1, 23) * 60, in: timeZone)
    }
}
