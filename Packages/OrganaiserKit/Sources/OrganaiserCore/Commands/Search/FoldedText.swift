import Foundation
import Synchronization

/// A text prepared for searching without regard to case and accents. It finds the same as Foundation does with
/// `[.caseInsensitive, .diacriticInsensitive]`, which looks at every character anew for every search: too slow for all
/// Tasks and Notes at every letter the user types.
struct FoldedText: Sendable {
    let text: String
    /// The text without case and accents, in UTF-8. nil when it has characters that do not fold one by one, such as
    /// combining accents, joined emoji or most Asian scripts: Foundation searches such a text itself.
    private let folded: [UInt8]?

    private static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

    init(_ text: String) {
        self.text = text
        folded = Self.fold(text)
    }

    func contains(_ part: FoldedText) -> Bool {
        guard let folded, let wanted = part.folded else {
            return text.range(of: part.text, options: Self.options) != nil
        }
        return Self.position(of: wanted, in: folded, from: 0) != nil
    }

    func starts(with part: FoldedText) -> Bool {
        guard let folded, let wanted = part.folded else {
            return text.range(of: part.text, options: Self.options.union(.anchored)) != nil
        }
        return !wanted.isEmpty && folded.starts(with: wanted)
    }

    enum Place { case wordStart, inside }

    /// Where the text has `word`: at the start of a word, if it is at one anywhere. nil when it does not have it.
    func place(of word: FoldedText) -> Place? {
        guard let folded, let wanted = word.folded else { return placeInText(of: word.text) }
        var start = 0
        var isInside = false
        while let found = Self.position(of: wanted, in: folded, from: start) {
            guard let before = Self.character(before: found, in: folded) else { return .wordStart }
            if !before.isLetter, !before.isNumber { return .wordStart }
            isInside = true
            start = found + 1  // Never in the middle of a character: no character starts with such a byte.
        }
        return isInside ? .inside : nil
    }

    private func placeInText(of word: String) -> Place? {
        var rest = text.startIndex..<text.endIndex
        var isInside = false
        while let found = text.range(of: word, options: Self.options, range: rest) {
            if found.lowerBound == text.startIndex { return .wordStart }
            let before = text[text.index(before: found.lowerBound)]
            if !before.isLetter, !before.isNumber { return .wordStart }
            isInside = true
            rest = text.index(after: found.lowerBound)..<text.endIndex
        }
        return isInside ? .inside : nil
    }

    // MARK: Bytes

    private static func position(of wanted: [UInt8], in text: [UInt8], from start: Int) -> Int? {
        guard !wanted.isEmpty, text.count - start >= wanted.count else { return nil }
        return text.withUnsafeBytes { text in
            wanted.withUnsafeBytes { wanted in
                guard let first = text.baseAddress, let sought = wanted.baseAddress,
                      let found = memmem(first + start, text.count - start, sought, wanted.count) else { return nil }
                return UnsafeRawPointer(found) - first
            }
        }
    }

    private static func character(before position: Int, in text: [UInt8]) -> Character? {
        guard position > 0 else { return nil }
        var start = position - 1
        while start > 0, text[start] & 0b1100_0000 == 0b1000_0000 { start -= 1 }
        return String(bytes: text[start..<position], encoding: .utf8)?.first
    }

    // MARK: Folding

    private static func fold(_ text: String) -> [UInt8]? {
        var result: [UInt8] = []
        result.reserveCapacity(text.utf8.count)
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x41...0x5A: result.append(UInt8(scalar.value) + 0x20)
            case 0x20...0x7E, 0x09, 0x0A: result.append(UInt8(scalar.value))
            case 0xA0..<UInt32(folds.count):
                guard let fold = folds[Int(scalar.value)] else { return nil }
                result.append(contentsOf: fold)
            // Punctuation, currencies, arrows, symbols and emoji that stand for themselves.
            case 0x2010...0x2027, 0x2030...0x205E, 0x20A0...0x20BF, 0x2190...0x27BF, 0x1F300...0x1F3FA,
                 0x1F400...0x1FAFF:
                result.append(contentsOf: UTF8.encode(scalar) ?? UTF8.encodedReplacementCharacter)
            default: return nil
            }
        }
        return result
    }

    /// What the letters of Latin, Greek and Cyrillic fold to, by their number; nil for those that do not fold to one.
    private static let folds: [[UInt8]?] = (UInt32(0)..<0x530).map { number in
        guard let scalar = Unicode.Scalar(number), scalar.properties.generalCategory != .unassigned,
              (0xA0...0x17F).contains(number) || (0x370...0x482).contains(number) || number >= 0x48A else { return nil }
        let folded = String(Character(scalar)).folding(options: options, locale: nil)
        return folded.unicodeScalars.count == 1 ? Array(folded.utf8) : nil
    }
}

/// The texts of Tasks and Notes as searches need them, kept from one letter the user types to the next.
final class SearchTexts: Sendable {
    struct Texts: Sendable {
        let title: FoldedText
        let body: FoldedText?

        /// Whether each of `words`, which have no spaces, is in one of the texts.
        func contains(every words: [FoldedText]) -> Bool {
            words.allSatisfy { title.contains($0) || body?.contains($0) ?? false }
        }
    }

    private let kept = Mutex<[UUID: Texts]>([:])

    func texts(of task: Task) -> Texts { texts(of: task.id, title: task.title, body: task.description) }

    func texts(of note: Note) -> Texts { texts(of: note.id, title: note.title, body: note.body) }

    private func texts(of id: UUID, title: String, body: String?) -> Texts {
        kept.withLock { kept in
            // Quick for texts that are still the same ones.
            if let known = kept[id], known.title.text == title, known.body?.text == body { return known }
            let new = Texts(title: FoldedText(title), body: body.map(FoldedText.init))
            kept[id] = new
            return new
        }
    }
}
