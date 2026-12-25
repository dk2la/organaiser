import Foundation

/// Makes up a Project key from the name of a Project: the first letters of its words, or the beginning of a single
/// one. Cyrillic letters become the Latin ones they sound like.
enum ProjectKeySuggestion {
    /// How many words give a letter.
    private static let mostWords = 4
    private static let lettersOfOneWord = 3

    private static let cyrillic: [Character: Character] = [
        "а": "A", "б": "B", "в": "V", "г": "G", "д": "D", "е": "E", "ё": "E", "ж": "Z", "з": "Z", "и": "I", "й": "Y",
        "к": "K", "л": "L", "м": "M", "н": "N", "о": "O", "п": "P", "р": "R", "с": "S", "т": "T", "у": "U", "ф": "F",
        "х": "H", "ц": "C", "ч": "C", "ш": "S", "щ": "S", "ы": "Y", "э": "E", "ю": "U", "я": "Y"
    ]

    /// A key that is not in `used`; empty when the name has too few letters.
    static func key(for name: String, avoiding used: Set<String>) -> String {
        let words = name.split(whereSeparator: \.isWhitespace).map { latinLetters(of: String($0)) }
            .filter { !$0.isEmpty }
        let letters = words.joined()
        guard letters.count >= Project.keyLength.lowerBound else { return "" }
        let isOneWord = words.count == 1
        let key = isOneWord
            ? String(letters.prefix(lettersOfOneWord)) : String(words.prefix(mostWords).compactMap(\.first))
        // What a taken key goes on with: the letters after it, then any letter.
        let rest = isOneWord ? letters.dropFirst(key.count) : words[min(words.count, mostWords) - 1].dropFirst()
        let longer = (1...max(rest.count, 1)).map { key + rest.prefix($0) }
        let free = ([key] + longer + "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map { key + String($0) }).first {
            $0.count <= Project.keyLength.upperBound && !used.contains($0)
        }
        return free ?? key
    }

    private static func latinLetters(of word: String) -> String {
        var letters = ""
        for character in word.lowercased() {
            if let letter = cyrillic[character] {
                letters.append(letter)
            } else {
                let latin = String(character).applyingTransform(.toLatin, reverse: false) ?? String(character)
                letters += latin.folding(options: .diacriticInsensitive, locale: nil).uppercased()
                    .filter { ("A"..."Z").contains($0) }
            }
        }
        return letters
    }
}
