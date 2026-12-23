/// Reads a date in words, as typed into a date menu: the days the text can mean, best first.
public struct ReadDate: Query {
    public static let name = "read_date"
    public static let summary = """
        Find the days a date written in English or Russian can mean, best first, from today in the user's \
        time zone. The text may be unfinished. Gives an empty list for a text that is not a date.
        """
    public static let argumentDescriptions = [
        "text": """
            The date alone, e.g. "tomorrow", "next monday", "in 3 days", "end of month", "25 dec", "пт", \
            "через неделю", "25.12" (day first) or "2026-12-25". Without a year it is the next such day, \
            today included.
            """
    ]

    public var text: String

    public init(text: String) {
        self.text = text
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> [DateMatch] {
        let today = Day(containing: context.now, in: context.timeZone)
        return DateReader(today: today).days(in: text).map { day in
            DateMatch(day: day, label: Self.label(for: day, today: today))
        }
    }

    /// "Today", "Tomorrow", "Fri, Dec 25", or "Fri, Jan 1, 2027" when the year is not this one.
    private static func label(for day: Day, today: Day) -> String {
        if day == today { return "Today" }
        if day == today.adding(days: 1) { return "Tomorrow" }
        let date = "\(weekdays[day.daysAfterMonday]), \(months[day.month - 1]) \(day.day)"
        return day.year == today.year ? date : "\(date), \(day.year)"
    }

    private static let weekdays = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    private static let months = [
        "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"
    ]
}

/// One day a text can mean.
public struct DateMatch: Hashable, Codable, Sendable {
    public var day: Day
    /// The day for a menu, e.g. "Tomorrow" or "Fri, Dec 25".
    public var label: String

    public init(day: Day, label: String) {
        self.day = day
        self.label = label
    }
}
