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

    /// The date as menus show it: "Fri, Dec 25", or "Fri, Jan 1, 2027" when the year is not this one. The order is the
    /// one of `locale`: "Fri 25 Dec" in the United Kingdom.
    func name(today: Day, in locale: Locale) -> String {
        formatted(in: locale) { style in
            let style = style.weekday(.abbreviated).month(.abbreviated).day()
            return year == today.year ? style : style.year()
        }
    }

    /// The days from this one to `last`: "Dec 14 – 27", or "Dec 28 – Jan 10" over the end of a month. In a locale that
    /// writes the day first, "14 – 27 Dec".
    func name(through last: Day, in locale: Locale) -> String {
        // Over the end of a year the system would add both years.
        guard year == last.year else { return "\(monthAndDay(in: locale)) – \(last.monthAndDay(in: locale))" }
        let style = Date.IntervalFormatStyle(locale: locale, calendar: locale.calendar, timeZone: .gmt)
            .month(.abbreviated).day()
        return (start(in: .gmt)..<last.start(in: .gmt)).formatted(style)
            .replacing("\u{2009}", with: " ")  // The thin spaces around the dash, which not every locale has.
    }

    /// "Dec 14" or "14 Dec".
    public func monthAndDay(in locale: Locale) -> String {
        formatted(in: locale) { $0.month(.abbreviated).day() }
    }

    private func formatted(in locale: Locale, _ fields: (Date.FormatStyle) -> Date.FormatStyle) -> String {
        let style = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, timeZone: .gmt)
        return start(in: .gmt).formatted(fields(style))
    }
}
