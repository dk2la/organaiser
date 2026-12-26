import Foundation

/// An amount of time as people write it, in minutes: "1h", "30 min", "полтора часа", "1 hour 20 minutes", "a week".
enum TimeAmount {
    typealias Read = (minutes: Int, count: Int)

    private static let hours: Set = ["h", "hr", "hrs", "hour", "hours", "ч", "час", "часа", "часов", "часик"]
    private static let minutes: Set = [
        "m", "min", "mins", "minute", "minutes", "м", "мин", "минута", "минуту", "минуты", "минут"
    ]
    private static let halfAnHour: [[String]] = [
        ["полчаса"], ["полчасика"], ["half", "an", "hour"], ["half", "a", "hour"], ["half", "hour"]
    ]
    private static let andAHalf: [[String]] = [["с", "половиной"], ["and", "a", "half"]]
    private static let oneAndAHalf: Set = ["полтора", "полторы"]
    /// A year: longer is a mistake.
    private static let longest = 366 * EventPhraseReader.minutesPerDay

    /// The amount that starts with the word at `index`, and how many words it has.
    /// - Parameter afterPreposition: whether "for" or "на" stands before it. Only then "an hour", days and weeks are
    ///   how long something takes.
    static func read(_ words: [String], at index: Int, afterPreposition: Bool) -> Read? {
        guard index < words.count else { return nil }
        let rest = words[index...]
        let read = halfAnHour.first { rest.starts(with: $0) }.map { (30, $0.count) }
            ?? compact(words[index])
            ?? (afterPreposition ? oneUnit(words, at: index) : nil)
            ?? numberAndUnit(words, at: index, afterPreposition: afterPreposition)
        return read.flatMap { (1...longest).contains($0.0) ? $0 : nil }
    }

    /// "1h", "90min", "1h30m", "1.5ч".
    private static func compact(_ word: String) -> Read? {
        guard let match = word.wholeMatch(of: /(\d{1,4}(?:[.,]\d)?)(\p{L}+)(?:(\d{1,2})(\p{L}*))?/),
              let number = number(String(match.1)) else { return nil }
        let unit = String(match.2)
        if minutes.contains(unit), match.3 == nil { return (Int(number.rounded()), 1) }
        guard hours.contains(unit) else { return nil }
        let rest = match.3.flatMap { Int($0) } ?? 0
        guard match.4.map({ $0.isEmpty || minutes.contains(String($0)) }) ?? true else { return nil }
        return (Int((number * 60).rounded()) + rest, 1)
    }

    /// "Час", "неделю", "час с половиной": one of them.
    private static func oneUnit(_ words: [String], at index: Int) -> Read? {
        guard let unit = unit(words[index], afterPreposition: true) else { return nil }
        let half = andAHalf.first { words[(index + 1)...].starts(with: $0) }
        return half.map { (unit * 3 / 2, 1 + $0.count) } ?? (unit, 1)
    }

    /// "2 часа", "an hour", "1 hour and 20 minutes", "полтора часа", "an hour and a half".
    private static func numberAndUnit(_ words: [String], at index: Int, afterPreposition: Bool) -> Read? {
        guard index + 1 < words.count,
              let number = number(words[index], inWords: afterPreposition),
              let unit = unit(words[index + 1], afterPreposition: afterPreposition) else { return nil }
        let read = (minutes: Int((number * Double(unit)).rounded()), count: 2)
        guard unit == 60 else { return read }
        let rest = words[(index + 2)...]
        if let half = andAHalf.first(where: { rest.starts(with: $0) }) {
            return (read.minutes + 30, read.count + half.count)
        }
        let next = rest.first.map { ["and", "и"].contains($0) } ?? false ? index + 3 : index + 2
        guard next + 1 < words.count, let more = self.number(words[next]), minutes.contains(words[next + 1]) else {
            return read
        }
        return (read.minutes + Int(more), next + 2 - index)
    }

    private static func unit(_ word: String, afterPreposition: Bool) -> Int? {
        if hours.contains(word) { return 60 }
        if minutes.contains(word) { return 1 }
        guard afterPreposition else { return nil }
        if DateWords.day.contains(word) { return EventPhraseReader.minutesPerDay }
        return DateWords.week.contains(word) ? 7 * EventPhraseReader.minutesPerDay : nil
    }

    private static func number(_ word: String, inWords: Bool = false) -> Double? {
        if oneAndAHalf.contains(word) { return 1.5 }
        if inWords, let number = DateWords.numbers[word] { return Double(number) }
        guard word.wholeMatch(of: /\d{1,4}(?:[.,]\d{1,2})?/) != nil else { return nil }
        return Double(word.replacing(",", with: "."))
    }
}
