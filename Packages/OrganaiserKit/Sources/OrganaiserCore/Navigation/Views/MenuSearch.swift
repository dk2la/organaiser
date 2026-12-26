import Foundation

/// Finds the entries of a menu that fit what the user typed, also with the Russian layout by mistake (`TypedText`).
struct MenuSearch {
    private let readings: [String]

    init(_ typed: String) {
        readings = TypedText.readings(of: typed.trimmed).map(Self.folded)
    }

    var isEmpty: Bool { readings.allSatisfy(\.isEmpty) }

    /// Whether the user typed `text` and nothing else.
    func isExactly(_ text: String) -> Bool { readings.contains(Self.folded(text)) }

    /// `entries` whose name fits, best first: the name itself, names that begin with the text, names with a word
    /// that does, names that contain it, and entries where only another word for it fits. Entries that fit
    /// equally well stay in order; without a text all stay.
    /// - Parameter insideWords: whether the text may also stand inside a word.
    func matches<Entry>(
        _ entries: [Entry], insideWords: Bool = true, name: (Entry) -> String,
        others: (Entry) -> [String] = { _ in [] }
    ) -> [Entry] {
        guard !isEmpty else { return entries }
        var ranked: [[Entry]] = Array(repeating: [], count: 5)
        for entry in entries {
            let last = insideWords ? 3 : 2
            if let rank = rank(of: name(entry)), rank <= last {
                ranked[rank].append(entry)
            } else if others(entry).contains(where: { rank(of: $0).map { $0 <= last } ?? false }) {
                ranked[4].append(entry)
            }
        }
        return ranked.flatMap(\.self)
    }

    private func rank(of name: String) -> Int? {
        let name = Self.folded(name)
        return readings.compactMap { rank(of: name, for: $0) }.min()
    }

    private func rank(of name: String, for typed: String) -> Int? {
        if name == typed { return 0 }
        if name.hasPrefix(typed) { return 1 }
        if name.contains(" " + typed) { return 2 }
        return name.contains(typed) ? 3 : nil
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }
}

/// The highlighted entry of a menu that is used with the keyboard. There is always one while the menu has
/// entries: the first until the user moves it, and again when the highlighted one is gone.
struct MenuHighlight<ID: Hashable> {
    private var chosen: ID?

    func id(in entries: [ID]) -> ID? {
        chosen.flatMap { entries.contains($0) ? $0 : nil } ?? entries.first
    }

    mutating func set(_ id: ID?) { chosen = id }

    /// Moves by so many entries and stops at the ends, or with `wraps` goes on at the other end.
    mutating func move(by step: Int, in entries: [ID], wraps: Bool = false) {
        guard let current = id(in: entries), let place = entries.firstIndex(of: current) else { return }
        let next = place + step
        let count = entries.count
        chosen = entries[wraps ? ((next % count) + count) % count : min(max(next, 0), count - 1)]
    }
}
