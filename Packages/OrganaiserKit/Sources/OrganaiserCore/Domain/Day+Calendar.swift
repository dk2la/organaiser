import Foundation

/// Weeks, months and years around a day.
extension Day {
    /// 0 for Monday to 6 for Sunday, whatever first weekday the user has chosen.
    var daysAfterMonday: Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return (calendar.component(.weekday, from: start(in: .gmt)) + 5) % 7
    }

    /// The Monday of the day's week.
    var startOfWeek: Day { adding(days: -daysAfterMonday) }

    var startOfMonth: Day { Day(year: year, month: month, day: 1) }
    var endOfMonth: Day { startOfMonth.adding(months: 1).adding(days: -1) }

    /// The same day `months` months later, or the last day of that month if it is shorter.
    func adding(months: Int) -> Day {
        let monthsSinceYearZero = year * 12 + month - 1 + months
        var result = Day(year: monthsSinceYearZero / 12, month: monthsSinceYearZero % 12 + 1, day: day)
        while !result.isValid, result.day > 28 { result.day -= 1 }
        return result
    }

    /// The date as menus show it: "Fri, Dec 25", or "Fri, Jan 1, 2027" when the year is not this one.
    func name(today: Day) -> String {
        let date = "\(Self.weekdayNames[daysAfterMonday]), \(Self.monthNames[month - 1]) \(day)"
        return year == today.year ? date : "\(date), \(year)"
    }

    /// The days from this one to `last`: "Dec 14 – 27", or "Dec 28 – Jan 10" over the end of a month.
    func name(through last: Day) -> String {
        "\(monthAndDay) – \((year, month) == (last.year, last.month) ? String(last.day) : last.monthAndDay)"
    }

    /// "Dec 14".
    public var monthAndDay: String { "\(Self.monthNames[month - 1]) \(day)" }

    private static let weekdayNames = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    private static let monthNames = [
        "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"
    ]
}
