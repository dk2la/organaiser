/// Finds the days a text in English or Russian can mean, seen from `today`.
///
/// It lists the known phrases with the day each means and keeps those the text fits, so it works
/// while the text is still being typed.
struct DateReader {
    let today: Day

    /// The matching days without repeats: phrases written in full first, then the nearest day.
    func days(in text: String) -> [Day] {
        let words = DatePhrase.words(in: text)
        let meanings = nearDays + weekdays + periods + ends + amounts(in: words) + monthDays(in: words)
        let matches = meanings.compactMap { phrase, day in
            phrase.match(words).map { (match: $0, day: day) }
        }
        var seen: Set<Day> = []
        return (numericDays(in: words) + matches.sorted { ($0.match, $0.day) < ($1.match, $1.day) }.map(\.day))
            .filter { $0.year <= Self.lastYear && seen.insert($0).inserted }
    }

    /// The days a text means that is written to its end and stands inside a longer one, best first. There a number
    /// alone is no day, and neither is an amount of time without "in".
    func writtenDays(in text: String) -> [Day] {
        let words = DatePhrase.words(in: text)
        guard let first = words.first else { return [] }
        let amounts = DateWords.after.contains(first) ? amounts(in: words) : []
        let meanings = nearDays + weekdays + periods + ends + amounts + (words.count > 1 ? monthDays(in: words) : [])
        let days = meanings.filter { $0.phrase.match(words) == .complete }.map(\.day)
        return numericDays(in: words) + days.filter { $0.year <= Self.lastYear }.sorted()
    }

    /// A day is written with a year of four digits.
    private static let lastYear = 9999

    typealias Meaning = (phrase: DatePhrase, day: Day)

    private var nearDays: [Meaning] {
        [
            (DatePhrase(words: [["today", "сегодня"]]), today),
            (DatePhrase(words: [["tomorrow", "tmr", "tmrw", "завтра"]]), today.adding(days: 1)),
            (DatePhrase(words: [["послезавтра"]]), today.adding(days: 2)),
            (DatePhrase(words: [["day"], ["after"], ["tomorrow"]]), today.adding(days: 2))
        ]
    }

    private var weekdays: [Meaning] {
        let monday = today.startOfWeek
        return DateWords.weekdays.enumerated().flatMap { offset, names -> [Meaning] in
            let inThisWeek = monday.adding(days: offset)
            let inNextWeek = inThisWeek.adding(days: 7)
            let coming = inThisWeek < today ? inNextWeek : inThisWeek
            var meanings = [
                (DatePhrase(words: [names]), coming),
                (DatePhrase(words: [DateWords.next, names]), inNextWeek)
            ]
            // On a Friday "Friday" is today, but it may well mean the one after.
            if inThisWeek == today { meanings.append((DatePhrase(words: [names]), inNextWeek)) }
            return meanings
        }
    }

    /// "Next week", "next month" and "next year" mean their first day; the weekend is its first day still ahead.
    private var periods: [Meaning] {
        let nextWeek = today.startOfWeek.adding(days: 7)
        let saturday = today.startOfWeek.adding(days: 5)
        return [
            (DatePhrase(words: [DateWords.next, DateWords.week]), nextWeek),
            (DatePhrase(words: [DateWords.next, DateWords.month]), today.startOfMonth.adding(months: 1)),
            (DatePhrase(words: [DateWords.next, DateWords.year]), Day(year: today.year + 1, month: 1, day: 1)),
            (DatePhrase(words: [DateWords.weekend]), max(saturday, today)),
            (DatePhrase(words: [DateWords.next, DateWords.weekend]), saturday.adding(days: 7))
        ]
    }

    /// "End of month" and the like. The end of a week is its Friday, if that is still ahead, or its Sunday.
    private var ends: [Meaning] {
        let friday = today.startOfWeek.adding(days: 4)
        let ofThis = [
            (DateWords.week, friday),
            (DateWords.week, friday.adding(days: 2)),
            (DateWords.month, today.endOfMonth),
            (DateWords.year, Day(year: today.year, month: 12, day: 31))
        ]
        let ofNext = [
            (DateWords.week, friday.adding(days: 7)),
            (DateWords.week, friday.adding(days: 9)),
            (DateWords.month, today.startOfMonth.adding(months: 1).endOfMonth),
            (DateWords.year, Day(year: today.year + 1, month: 12, day: 31))
        ]
        return ofThis.filter { $0.1 >= today }.map { (DatePhrase(words: [DateWords.end, $0.0]), $0.1) }
            + ofNext.map { (DatePhrase(words: [DateWords.end, DateWords.next, $0.0]), $0.1) }
    }

    /// An amount of time from today: "in 3 days", "3 days", "через неделю".
    private func amounts(in words: [String]) -> [Meaning] {
        var meanings = units(1).map { unit, day in (DatePhrase(words: [DateWords.after, unit]), day) }
        for (index, word) in words.prefix(2).enumerated() {
            guard let number = Self.number(word) else { continue }
            if index == 1 {
                meanings += units(number).map { (DatePhrase(words: [DateWords.after, [word], $0.0]), $0.1) }
            } else if words.count > 1 {  // A number alone is not an amount yet.
                meanings += units(number).map { (DatePhrase(words: [[word], $0.0]), $0.1) }
            }
        }
        return meanings
    }

    /// Each unit of time with the day `count` of them from today.
    private func units(_ count: Int) -> [(Set<String>, Day)] {
        [
            (DateWords.day, today.adding(days: count)),
            (DateWords.week, today.adding(days: count * 7)),
            (DateWords.month, today.adding(months: count)),
            (DateWords.year, today.adding(months: count * 12))
        ]
    }

    /// A number in digits (four at most) or as a word.
    private static func number(_ word: String) -> Int? {
        DateWords.numbers[word] ?? digits(word, count: 1...4)
    }

    static func digits(_ text: String, count: ClosedRange<Int>) -> Int? {
        guard count.contains(text.count), text.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return Int(text)
    }
}
