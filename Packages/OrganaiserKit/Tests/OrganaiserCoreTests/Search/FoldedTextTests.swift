import Foundation
@testable import OrganaiserCore
import Testing

/// The quick search has to find exactly what Foundation finds.
struct FoldedTextTests {
    private static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

    /// Letters that look alike, accents of every kind, and characters that need several or change their number.
    private static let pieces = [
        "a", "A", "á", "Å", "a\u{301}", "e", "É", "ё", "Е", "е", "и", "й", "И\u{306}", "o", "ø", "Ö", "l", "ł", "ı", "İ",
        "I", "s", "ß", "ss", "ſ", "æ", "ae", "n", "ñ", "ŉ", "ς", "σ", "Σ", "ά", "α", "ﬁ", "fi", "k", "K", " ", " ",
        " ", "\n", "\r\n", "-", "—", "…", "«", "1", "²", "✅", "🎉", "❤", "❤️", "👨‍👩‍👧", "👍", "👍🏽", "🇷🇺", "漢", "が", "か", "각", "가"
    ]

    private static func text(_ length: ClosedRange<Int>) -> String {
        (0..<Int.random(in: length)).compactMap { _ in pieces.randomElement() }.joined()
    }

    @Test func itFindsWhatFoundationFinds() {
        for _ in 0..<20_000 {
            let text = Self.text(0...12), part = Self.text(1...2)
            let (folded, wanted) = (FoldedText(text), FoldedText(part))
            #expect(
                folded.contains(wanted) == (text.range(of: part, options: Self.options) != nil), "\(part) in \(text)")
            #expect(
                folded.starts(with: wanted)
                    == (text.range(of: part, options: Self.options.union(.anchored)) != nil), "\(part) at \(text)")
        }
    }

    @Test(arguments: [
        ("Fix the kitchen sink", "kit", FoldedText.Place.wordStart), ("Fix the kitchen sink", "fix", .wordStart),
        ("Fix the kitchen sink", "chen", .inside), ("Prefix, fix", "fix", .wordStart), ("Prefix", "fix", .inside),
        ("Купить чайник", "чаи", .wordStart), ("Купить чайник", "ник", .inside), ("Купить (чайник)", "чай", .wordStart),
        ("Größe", "öß", .inside), ("e\u{301}tude x", "tude", .inside), ("2nd", "nd", .inside)
    ])
    func itKnowsWhereAWordStarts(text: String, word: String, place: FoldedText.Place) {
        #expect(FoldedText(text).place(of: FoldedText(word)) == place)
    }

    @Test func whatIsNotThereHasNoPlace() {
        #expect(FoldedText("Fix the sink").place(of: FoldedText("tap")) == nil)
        #expect(FoldedText("").place(of: FoldedText("tap")) == nil)
        #expect(!FoldedText("Fix").contains(FoldedText("")))
        #expect(!FoldedText("Fix").starts(with: FoldedText("")))
    }

    @Test func aChangedTextIsSearchedAsItIsNow() {
        let texts = SearchTexts()
        var task = Task(
            id: UUID(), key: TaskKey(prefix: "T", number: 1), title: "Buy milk", statusID: Status.backlog.id,
            createdAt: .now)
        #expect(texts.texts(of: task).contains(every: [FoldedText("milk")]))
        task.title = "Buy tea"
        task.description = "Green"
        #expect(!texts.texts(of: task).contains(every: [FoldedText("milk")]))
        #expect(texts.texts(of: task).contains(every: [FoldedText("tea"), FoldedText("green")]))
    }

    @Test func theFirstAreThoseOfASortedList() {
        for _ in 0..<200 {
            let numbers = (0..<Int.random(in: 0...60)).map { (rank: Int.random(in: 0...9), place: $0) }
            let count = Int.random(in: 0...12)
            let first = numbers.first(count) { $0.rank < $1.rank }
            let sorted = numbers.sorted { ($0.rank, $0.place) < ($1.rank, $1.place) }.prefix(count)
            #expect(first.map(\.place) == sorted.map(\.place))
        }
    }
}
