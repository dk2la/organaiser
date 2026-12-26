import Foundation

/// A time of day as people write it: "15:00", "3 pm", "в 3 часа дня", or only "at 3".
struct ClockTime: Hashable {
    enum Half { case morning, evening }

    var hour: Int
    var minute = 0
    /// Which half of the day, if that is written.
    var half: Half?
    /// Written as an hour alone or in words, where 3 in the afternoon is more likely than 3 at night.
    var isSpoken = false

    /// Minutes after midnight.
    /// - Parameter otherHalf: the half that the words around the time say.
    func minutes(in otherHalf: Half? = nil) -> Int {
        var hour = hour
        switch half ?? otherHalf {
        case .morning: if hour == 12 { hour = 0 }
        case .evening: if hour < 12 { hour += 12 }
        case nil: if isSpoken, (1...6).contains(hour) { hour += 12 }
        }
        return hour * 60 + minute
    }

    /// What a field for a time holds: also "1530" and an hour alone. nil when it is no time.
    init?(typed text: String) {
        let words = EventPhraseReader.words(in: text)
        if let word = words.first, words.count == 1, let match = word.wholeMatch(of: /(\d{1,2})(\d\d)/),
           let hour = Int(match.1), let minute = Int(match.2), hour < 24, minute < 60 {
            self.init(hour: hour, minute: minute)
            return
        }
        guard let read = Self.read(words, at: 0, afterPreposition: true), read.count == words.count else { return nil }
        self = read.time
    }

    init(hour: Int, minute: Int = 0, half: Half? = nil, isSpoken: Bool = false) {
        self.hour = hour
        self.minute = minute
        self.half = half
        self.isSpoken = isSpoken
    }
}

// MARK: - Reading

extension ClockTime {
    typealias Read = (time: ClockTime, count: Int)

    static let hourWords: Set = ["час", "часа", "часов", "ч", "o'clock", "o’clock", "oclock"]

    private static let names: [String: ClockTime] = [
        "noon": ClockTime(hour: 12), "полдень": ClockTime(hour: 12),
        "midnight": ClockTime(hour: 0), "полночь": ClockTime(hour: 0)
    ]

    /// "Полтретьего" is half past two.
    private static let halfHours: [String: Int] = [
        "полпервого": 12, "полвторого": 1, "полтретьего": 2, "полчетвертого": 3, "полпятого": 4, "полшестого": 5,
        "полседьмого": 6, "полвосьмого": 7, "полдевятого": 8, "полдесятого": 9, "полодиннадцатого": 10,
        "полдвенадцатого": 11
    ]

    /// The time that starts with the word at `index`, and how many words it has.
    /// - Parameter afterPreposition: whether "at" or "в" stands before it. Only then an hour alone is a time.
    static func read(_ words: [String], at index: Int, afterPreposition: Bool) -> Read? {
        guard index < words.count else { return nil }
        let word = words[index]
        if let time = names[word] { return (time, 1) }
        if afterPreposition, let hour = halfHours[word] {
            return withHalf((ClockTime(hour: hour, minute: 30, isSpoken: true), 1), in: words, at: index)
        }
        return digits(words, at: index, afterPreposition: afterPreposition)
            ?? (afterPreposition ? hourInWords(words, at: index) : nil)
    }

    private static func digits(_ words: [String], at index: Int, afterPreposition: Bool) -> Read? {
        let word = words[index]
        if let match = word.wholeMatch(of: /(\d{1,2})([:.])(\d\d)(am|pm)?/) {
            // "10.11" is a day.
            guard match.2 == ":" || afterPreposition, let hour = Int(match.1), let minute = Int(match.3) else {
                return nil
            }
            let time = ClockTime(hour: hour, minute: minute, half: match.4.flatMap { half(String($0), hour: hour) })
            return withHalf((time, 1), in: words, at: index)
        }
        guard let match = word.wholeMatch(of: /(\d{1,2})(am|pm|ч)?/), let hour = Int(match.1) else { return nil }
        if let suffix = match.2, let half = half(String(suffix), hour: hour) {
            return valid((ClockTime(hour: hour, half: half), 1))
        }
        return hourAlone(hour, words, at: index, afterPreposition: afterPreposition)
    }

    /// "3 pm", "8 вечера", and after a preposition also "3", "3 часа" and "3 дня": three o'clock in the afternoon.
    private static func hourAlone(
        _ hour: Int, _ words: [String], at index: Int, afterPreposition: Bool
    ) -> Read? {
        var count = 1
        if afterPreposition, index + 1 < words.count, hourWords.contains(words[index + 1]) { count = 2 }
        let spoken = ClockTime(hour: hour, isSpoken: true)
        guard let read = withHalf((spoken, count), in: words, at: index) else { return nil }
        if afterPreposition { return read }
        // "3 дня" without "в" is an amount of days.
        return read.time.half != nil && words[index + 1] != "дня" ? read : nil
    }

    /// "At seven", "в семь вечера", "в час". With more words behind it, it may count something else: "в два магазина".
    private static func hourInWords(_ words: [String], at index: Int) -> Read? {
        if words[index] == "час" {
            return withHalf((ClockTime(hour: 1, isSpoken: true), 1), in: words, at: index)
        }
        guard !["a", "an", "пару", "одну"].contains(words[index]), let hour = DateWords.numbers[words[index]],
              let read = hourAlone(hour, words, at: index, afterPreposition: true) else { return nil }
        return read.count > 1 || index + 1 == words.count ? read : nil
    }

    /// Takes in "pm" or "вечера" behind the time.
    private static func withHalf(_ read: Read, in words: [String], at index: Int) -> Read? {
        let next = index + read.count
        guard read.time.half == nil, next < words.count, let half = half(words[next], hour: read.time.hour) else {
            return valid(read)
        }
        var time = read.time
        time.half = half
        return valid((time, read.count + 1))
    }

    private static func half(_ word: String, hour: Int) -> Half? {
        switch word {
        case "am", "a.m", "утра": .morning
        case "pm", "p.m", "дня", "вечера": .evening
        case "ночи": (9...11).contains(hour) ? .evening : .morning
        default: nil
        }
    }

    private static func valid(_ read: Read) -> Read? {
        let hours = read.time.half == nil ? 0...23 : 1...12
        return hours.contains(read.time.hour) && read.time.minute < 60 ? read : nil
    }
}
