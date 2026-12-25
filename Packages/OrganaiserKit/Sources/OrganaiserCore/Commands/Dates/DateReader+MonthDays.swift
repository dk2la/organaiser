/// Days written with a day of a month.
extension DateReader {
    /// The year in a date: given, or left out (or not typed to its end yet).
    private enum Year {
        case given(Int)
        case open

        /// Four digits, or two for a year of this century; nil for a text that cannot become a year.
        init?(_ text: String) {
            guard let number = DateReader.digits(text, count: 1...4), text.first != "0" || text.count == 2 else {
                return nil
            }
            switch text.count {
            case 4: self = .given(number)
            case 2: self = .given(2000 + number)
            default: self = .open
            }
        }
    }

    /// Dates in digits: "25.12", "25.12.2028", "25/12", "2028-12-25". The day comes first, except in ISO
    /// days; with slashes the American order is the second guess.
    func numericDays(in words: [String]) -> [Day] {
        guard let date = words.first,
              words.count == 1 || words.count == 2 && DateWords.yearSuffix.contains(words[1]),
              let separator = date.first(where: { ".-/".contains($0) })
        else { return [] }
        let parts = date.split(separator: separator, omittingEmptySubsequences: false).map(String.init)
        if parts.count == 3, parts[0].count == 4 {
            guard let year = Year(parts[0]) else { return [] }
            return [day(parts[2], month: parts[1], year: year)].compactMap(\.self)
        }
        guard parts.count == 2 || parts.count == 3, let year = parts.count == 3 ? Year(parts[2]) : .open else {
            return []
        }
        let dayFirst = day(parts[0], month: parts[1], year: year)
        let monthFirst = separator == "/" ? day(parts[1], month: parts[0], year: year) : nil
        return [dayFirst, monthFirst].compactMap(\.self)
    }

    /// Dates with the month as a word, "25 dec", "December 25, 2028", "25 декабря 2028 г.",
    /// and a day of the month alone, "25" or "25 числа".
    func monthDays(in words: [String]) -> [Meaning] {
        guard let dayIndex = words.prefix(2).firstIndex(where: { Self.digits($0, count: 1...2) != nil }),
              let dayNumber = Self.digits(words[dayIndex], count: 1...2)
        else { return [] }
        let dayForms: Set = [words[dayIndex]]
        var meanings: [Meaning] = []
        if dayIndex == 0, let day = next(day: dayNumber) {
            meanings.append((DatePhrase(words: [dayForms]), day))
            meanings.append((DatePhrase(words: [dayForms, DateWords.dayOfMonth]), day))
        }
        // The month is needed to tell which day it is, so the day alone does not offer every month.
        guard words.count > 1, let year = words.count > 2 ? Year(words[2]) : .open else { return meanings }
        let rest = words.dropFirst(2).enumerated().map { index, word in
            index == 0 ? [word] : DateWords.yearSuffix
        }
        for (index, names) in DateWords.months.enumerated() {
            guard let day = day(dayNumber, month: index + 1, year: year) else { continue }
            let date = dayIndex == 0 ? [dayForms, names] : [names, dayForms]
            meanings.append((DatePhrase(words: date + rest), day))
        }
        return meanings
    }

    private func day(_ day: String, month: String, year: Year) -> Day? {
        guard let day = Self.digits(day, count: 1...2), let month = Self.digits(month, count: 1...2) else {
            return nil
        }
        return self.day(day, month: month, year: year)
    }

    /// The day in the given year, or the next one from today; nil if there is no such day.
    private func day(_ day: Int, month: Int, year: Year) -> Day? {
        switch year {
        case .given(let year):
            let day = Day(year: year, month: month, day: day)
            return day.isValid ? day : nil
        case .open:
            // 29 February can be eight years away (2096 to 2104).
            return (today.year...today.year + 8).lazy
                .map { Day(year: $0, month: month, day: day) }
                .first { $0 >= today && $0.isValid }
        }
    }

    /// The next day with this number, today included. No two months in a row lack a day up to 31.
    private func next(day: Int) -> Day? {
        (0...2).lazy
            .map { today.startOfMonth.adding(months: $0) }
            .map { Day(year: $0.year, month: $0.month, day: day) }
            .first { $0 >= today && $0.isValid }
    }
}
