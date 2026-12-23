import Foundation

/// Finds the entries of a menu that fit what the user typed.
struct MenuSearch {
    private let typed: String

    init(_ typed: String) {
        self.typed = Self.folded(typed.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var isEmpty: Bool { typed.isEmpty }

    /// `entries` whose name fits, best first: the name itself, names that begin with the text, names with a word
    /// that does, names that contain it, and entries where only another word for it fits. Entries that fit
    /// equally well stay in order; without a text all stay.
    func matches<Entry>(
        _ entries: [Entry], name: (Entry) -> String, others: (Entry) -> [String] = { _ in [] }
    ) -> [Entry] {
        guard !isEmpty else { return entries }
        var ranked: [[Entry]] = Array(repeating: [], count: 5)
        for entry in entries {
            if let rank = rank(of: name(entry)) {
                ranked[rank].append(entry)
            } else if others(entry).contains(where: { rank(of: $0) != nil }) {
                ranked[4].append(entry)
            }
        }
        return ranked.flatMap(\.self)
    }

    private func rank(of name: String) -> Int? {
        let name = Self.folded(name)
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

    /// Moves by so many entries and stops at the ends.
    mutating func move(by step: Int, in entries: [ID]) {
        guard let current = id(in: entries), let place = entries.firstIndex(of: current) else { return }
        chosen = entries[min(max(place + step, 0), entries.count - 1)]
    }
}
