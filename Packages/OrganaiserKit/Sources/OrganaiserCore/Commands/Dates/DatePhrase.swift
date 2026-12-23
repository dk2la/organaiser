import Foundation

/// A way to write a date: one set of accepted forms per word, e.g. `[["next"], ["monday", "mon"]]`.
struct DatePhrase {
    enum Match: Int, Comparable {
        /// Every word is written in full.
        case complete
        /// Only the end of the last word is missing.
        case unfinishedWord
        /// Whole words are missing.
        case missingWords

        static func < (lhs: Match, rhs: Match) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    let words: [Set<String>]

    /// How `typed` fits the phrase; nil if it does not. Only the last typed word may be unfinished.
    func match(_ typed: [String]) -> Match? {
        guard let last = typed.last, typed.count <= words.count,
              zip(typed.dropLast(), words).allSatisfy({ $1.contains($0) })
        else { return nil }
        let lastForms = words[typed.count - 1]
        guard lastForms.contains(where: { $0.hasPrefix(last) }) else { return nil }
        if typed.count < words.count { return .missingWords }
        return lastForms.contains(last) ? .complete : .unfinishedWord
    }
}

extension DatePhrase {
    /// `text` as words to match: lower case, "е" for "ё", without punctuation at the ends of words and
    /// without words that do not change the day ("on Friday", "the end of the month", "в эту пятницу").
    static func words(in text: String) -> [String] {
        let folded = text.precomposedStringWithCanonicalMapping.lowercased()
            .replacingOccurrences(of: "ё", with: "е")
        var words = separatingNumbers(in: folded).split(whereSeparator: \.isWhitespace)
            .map(withoutPunctuation)
            .filter { !$0.isEmpty && $0 != "of" && $0 != "the" }
        for index in words.indices.dropFirst().reversed()
        where DateWords.ordinalEndings.contains(words[index]) && words[index - 1].allSatisfy(\.isNumber) {
            words.remove(at: index)
        }
        // The only word may be the beginning of another one: "в" of "вторник".
        while words.count > 1, let first = words.first, DateWords.leading.contains(first) {
            words.removeFirst()
        }
        return words
    }

    /// `word` without the punctuation around it; "-" stays in front, where it is a minus.
    private static func withoutPunctuation(_ word: Substring) -> String {
        let end = word.lastIndex { !".,-/".contains($0) }.map(word.index(after:)) ?? word.startIndex
        return String(word[..<end].drop { ".,".contains($0) })
    }

    /// Puts a space between a number and a word: "3d" is "3 d" and "25-го" is "25- го".
    private static func separatingNumbers(in text: String) -> String {
        var result = ""
        var previous: Character = " "
        for character in text {
            if previous.isNumber && character.isLetter || previous.isLetter && character.isNumber {
                result.append(" ")
            }
            result.append(character)
            if character != "-" { previous = character }
        }
        return result
    }
}
