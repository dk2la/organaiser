import Foundation

/// Finds the day, the time and the length in an Event written in one line. What it does not understand is the title,
/// and so is a second day or time.
struct EventPhraseReader {
    static let minutesPerDay = 24 * 60
    private static let usualLength = 60

    private static let atWords: Set = ["at", "в", "во"]
    private static let fromWords: Set = ["from", "с", "со", "between"]
    private static let byWords: Set = ["by", "к", "ко"]
    private static let untilWords: Set = ["to", "till", "until", "до", "по", "-"]
    private static let forWords: Set = ["for", "на"]
    private static let mostDayWords = 6

    /// Which half of the day words around the time say.
    private static let halves: [([String], ClockTime.Half)] = [
        (["утром"], .morning), (["in", "the", "morning"], .morning),
        (["вечером"], .evening), (["in", "the", "evening"], .evening), (["in", "the", "afternoon"], .evening),
        (["tonight"], .evening)
    ]
    /// The same, right behind a day.
    private static let halvesOfDay: [String: ClockTime.Half] = [
        "morning": .morning, "afternoon": .evening, "evening": .evening
    ]

    private let written: [Substring]
    private let words: [String]
    private let now: Date
    private let timeZone: TimeZone
    private let dates: DateReader

    /// The words that are not part of the title.
    private var used: Set<Int> = []
    private var days: [Day] = []
    private var start: ClockTime?
    private var end: ClockTime?
    private var length: Int?
    private var half: ClockTime.Half?
    private var halfWords: Range<Int>?

    static func phrase(in text: String, now: Date, timeZone: TimeZone) -> EventPhrase {
        var reader = EventPhraseReader(text, now: now, timeZone: timeZone)
        reader.read()
        return reader.phrase
    }

    private init(_ text: String, now: Date, timeZone: TimeZone) {
        written = text.split(whereSeparator: \.isWhitespace)
        words = Self.words(in: text)
        self.now = now
        self.timeZone = timeZone
        dates = DateReader(today: Day(containing: now, in: timeZone))
    }

    /// The words as they are compared: lower case, "е" for "ё", one kind of dash, no punctuation around them.
    static func words(in text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map { word in
            let folded = word.lowercased()
                .replacing("ё", with: "е").replacing("–", with: "-").replacing("—", with: "-")
            return folded.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?()[]«»\"“”"))
        }
    }

    // MARK: Reading

    private mutating func read() {
        var index = 0
        while index < words.count {
            guard let count = readRange(at: index) ?? readTimeFromNow(at: index) ?? readLength(at: index)
                ?? readTime(at: index) ?? readHalf(at: index) ?? readDay(at: index)
            else {
                index += 1
                continue
            }
            used.formUnion(index..<(index + count))
            index += count
        }
    }

    /// "15:00-16:30", "10-12", "с 15 до 16", "from 3 to 4 pm".
    private mutating func readRange(at index: Int) -> Int? {
        guard start == nil else { return nil }
        let isAfterPreposition = Self.fromWords.contains(words[index]) || Self.atWords.contains(words[index])
        let first = isAfterPreposition ? index + 1 : index
        guard first < words.count else { return nil }
        if let (from, until) = Self.times(inOneWord: words[first]) {
            (start, end) = (from, until)
            return first + 1 - index
        }
        guard let from = ClockTime.read(words, at: first, afterPreposition: isAfterPreposition) else { return nil }
        let next = first + from.count
        guard next < words.count,
              Self.untilWords.contains(words[next]) || words[index] == "between" && words[next] == "and",
              let until = ClockTime.read(words, at: next + 1, afterPreposition: true) else { return nil }
        (start, end) = (from.time, until.time)
        return next + 1 + until.count - index
    }

    private static func times(inOneWord word: String) -> (ClockTime, ClockTime)? {
        let parts = word.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2, let from = ClockTime.read(parts, at: 0, afterPreposition: true),
              let until = ClockTime.read(parts, at: 1, afterPreposition: true),
              from.count == 1, until.count == 1 else { return nil }
        // "25-12" is a day, and so is "12-10".
        let isInOrder = from.time.hour < until.time.hour || !from.time.isSpoken || !until.time.isSpoken
        return isInOrder ? (from.time, until.time) : nil
    }

    /// "In 20 minutes", "через час".
    private mutating func readTimeFromNow(at index: Int) -> Int? {
        guard start == nil, days.isEmpty, DateWords.after.contains(words[index]),
              let amount = TimeAmount.read(words, at: index + 1, afterPreposition: true),
              amount.minutes < Self.minutesPerDay else { return nil }
        // Nobody means a time to the minute.
        let step = 5.0 * 60
        let time = (now.timeIntervalSinceReferenceDate + Double(amount.minutes) * 60) / step
        let date = Date(timeIntervalSinceReferenceDate: time.rounded(.up) * step)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        days = [Day(containing: date, in: timeZone)]
        start = ClockTime(hour: calendar.component(.hour, from: date), minute: calendar.component(.minute, from: date))
        return amount.count + 1
    }

    private mutating func readLength(at index: Int) -> Int? {
        guard length == nil else { return nil }
        let isAfterPreposition = Self.forWords.contains(words[index])
        let first = isAfterPreposition ? index + 1 : index
        guard let amount = TimeAmount.read(words, at: first, afterPreposition: isAfterPreposition) else { return nil }
        length = amount.minutes
        return first + amount.count - index
    }

    private mutating func readTime(at index: Int) -> Int? {
        guard start == nil else { return nil }
        let word = words[index]
        let isAfterAt = Self.atWords.contains(word)
        let isAfterPreposition = isAfterAt || Self.fromWords.contains(word) || Self.byWords.contains(word)
        let first = isAfterPreposition ? index + 1 : index
        guard let read = ClockTime.read(words, at: first, afterPreposition: isAfterAt),
              // "В 10.11" is a day.
              words[first].contains(":") || dates.writtenDays(in: words[first]).isEmpty else { return nil }
        start = read.time
        return first + read.count - index
    }

    /// "Вечером", "in the morning". It says more about the time, or stays in the title when there is none.
    private mutating func readHalf(at index: Int) -> Int? {
        guard half == nil else { return nil }
        let found = Self.halves.first { words[index...].starts(with: $0.0) }.map { ($0.1, $0.0.count) }
            ?? (used.contains(index - 1) && !days.isEmpty ? Self.halvesOfDay[words[index]].map { ($0, 1) } : nil)
        guard let (half, count) = found else { return nil }
        if words[index] == "tonight", days.isEmpty { days = [dates.today] }
        self.half = half
        halfWords = index..<(index + count)
        return count
    }

    private mutating func readDay(at index: Int) -> Int? {
        let first = Self.fromWords.contains(words[index]) ? index + 1 : index
        guard days.isEmpty, let found = day(at: first) else { return nil }
        days = found.days
        let next = first + found.count
        // "Friday, Dec 25": the date says more than the day of the week.
        guard let date = day(at: next) else { return next - index }
        days = date.days
        return next + date.count - index
    }

    /// The day in the most words from `index` on.
    private func day(at index: Int) -> (days: [Day], count: Int)? {
        guard index < words.count else { return nil }
        for count in (1...min(Self.mostDayWords, words.count - index)).reversed() {
            let words = words[index..<(index + count)]
            // "The" and "of" mean nothing to a day, but here they may belong to the title. "3.5" and "1/2" are numbers.
            guard let last = words.last, last != "the", last != "of",
                  count > 1 || !last.contains(where: { "./-".contains($0) }) || last.filter(\.isNumber).count > 2
            else { continue }
            let days = dates.writtenDays(in: words.joined(separator: " "))
            if !days.isEmpty { return (days, count) }
        }
        return nil
    }

    // MARK: What it means

    private var phrase: EventPhrase {
        let startMinute = start.map { start in
            // "From 3 to 4 pm": both are in the afternoon, but not in "from 11 to 1 pm".
            guard let end, start.half == nil, let half = end.half else { return start.minutes(in: half) }
            let together = start.minutes(in: half)
            return together < end.minutes() ? together : start.minutes(in: self.half)
        }
        return EventPhrase(
            title: title, day: day(startingAt: startMinute), startMinute: startMinute,
            length: startMinute.flatMap(lengthUntilEnd) ?? length
                ?? (startMinute == nil ? Self.minutesPerDay : Self.usualLength))
    }

    private func lengthUntilEnd(from startMinute: Int) -> Int? {
        guard let end else { return nil }
        var endMinute = end.minutes(in: half)
        // "С 9 до 7": until seven in the evening.
        if endMinute <= startMinute, end.half == nil, end.hour < 12 { endMinute += Self.minutesPerDay / 2 }
        if endMinute <= startMinute { endMinute += Self.minutesPerDay }
        return (endMinute - startMinute) % Self.minutesPerDay == 0
            ? nil : (endMinute - startMinute) % Self.minutesPerDay
    }

    /// On a Friday "Friday" is today, unless the time is over: then it is the next one.
    private func day(startingAt startMinute: Int?) -> Day {
        guard let first = days.first else { return dates.today }
        guard let startMinute, first == dates.today, days.count > 1, let next = days.last,
              first.date(atMinute: startMinute, in: timeZone) < now else { return first }
        return next
    }

    private var title: String {
        var used = used
        // Without a time "вечером" is all that says when.
        if start == nil, let halfWords { used.subtract(halfWords) }
        let text = written.enumerated().filter { !used.contains($0.offset) }.map { String($0.element) }
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,;:-–—"))
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}
