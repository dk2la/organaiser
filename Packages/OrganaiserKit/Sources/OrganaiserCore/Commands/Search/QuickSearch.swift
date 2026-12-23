import Foundation

/// Finds Tasks while the user types, for the command palette: few, and the likeliest first. It is not in the
/// catalog: Agents use `SearchTasks`, which gives every Task that fits.
public struct QuickSearch: Query {
    public static let name = "quick_search"

    /// A Task key, its start or its number, or words of the title or description.
    public var text: String
    /// The most Tasks to find besides the one with the key.
    public var limit: Int

    public init(text: String, limit: Int) {
        self.text = text
        self.limit = limit
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> QuickSearchResult {
        let state = context.state
        let texts = TypedText.readings(of: text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard texts.contains(where: { !$0.isEmpty }) else { return QuickSearchResult() }
        // The same lookup as for commands: the Task that holds the key now, then one that had it earlier.
        let withKey = texts.lazy.filter { $0.contains("-") }.compactMap { try? state.task(referencedBy: $0) }.first
        let patterns = texts.map(QuickSearchPattern.init)
        var found: [Match] = []
        for task in state.tasks.values where !task.isInTrash && task.id != withKey?.id {
            if let rank = patterns.compactMap({ $0.rank(of: task) }).min() {
                found.append(Match(task: task, rank: rank, isClosed: task.closedAt != nil))
            }
        }
        found.sort(by: <)
        return QuickSearchResult(
            withKey: withKey.flatMap { Self.result($0, in: state) },
            others: found.prefix(limit).compactMap { Self.result($0.task, in: state) })
    }

    private static func result(_ task: Task, in state: TrackerState) -> TaskSearchResult? {
        guard let status = state.status(of: task) else { return nil }
        return TaskSearchResult(
            task: task, status: status, project: task.projectID.flatMap { state.projects[$0] })
    }

    private struct Match {
        let task: Task
        let rank: QuickSearchRank
        let isClosed: Bool

        /// Better matches first, then open Tasks, then newer ones.
        static func < (lhs: Match, rhs: Match) -> Bool {
            if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
            if lhs.isClosed != rhs.isClosed { return rhs.isClosed }
            if lhs.task.createdAt != rhs.task.createdAt { return lhs.task.createdAt > rhs.task.createdAt }
            return lhs.task.id.uuidString < rhs.task.id.uuidString
        }
    }
}

public struct QuickSearchResult: Hashable, Codable, Sendable {
    /// The Task that has or had exactly this Task key.
    public var withKey: TaskSearchResult?
    /// The other Tasks that fit, best first.
    public var others: [TaskSearchResult] = []

    public init(withKey: TaskSearchResult? = nil, others: [TaskSearchResult] = []) {
        self.withKey = withKey
        self.others = others
    }
}

/// How well a Task fits, the best first.
private enum QuickSearchRank: Int, Comparable {
    case key, titleStart, titleWords, title, description

    static func < (lhs: QuickSearchRank, rhs: QuickSearchRank) -> Bool { lhs.rawValue < rhs.rawValue }
}

private struct QuickSearchPattern {
    let text: String
    let words: [String]
    /// "ORG-1" also finds ORG-12: the Project key and the first digits.
    let keyStart: (prefix: String, digits: String)?
    let number: Int?

    private static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

    init(_ text: String) {
        self.text = text
        words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        let parts = text.uppercased().split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        keyStart = parts.count == 2 && parts[1].allSatisfy(\.isNumber) ? (parts[0], parts[1]) : nil
        number = Int(text)
    }

    func rank(of task: Task) -> QuickSearchRank? {
        if let number, task.key.number == number { return .key }
        if let keyStart, task.allKeys.contains(where: {
            $0.prefix == keyStart.prefix && String($0.number).hasPrefix(keyStart.digits)
        }) { return .key }
        if task.title.range(of: text, options: Self.options.union(.anchored)) != nil { return .titleStart }
        var rank = QuickSearchRank.titleWords
        for word in words {
            switch place(of: word, in: task.title) {
            case .wordStart: break
            case .inside: rank = max(rank, .title)
            case nil:
                // Only what the title lacks is looked for further: that is what takes time.
                guard task.description?.range(of: word, options: Self.options) != nil
                    || (word.contains("-") && task.hasKey(in: [word])) else { return nil }
                rank = .description
            }
        }
        return rank
    }

    private enum Place { case wordStart, inside }

    private func place(of word: String, in title: String) -> Place? {
        var rest = title.startIndex..<title.endIndex
        var isInside = false
        while let found = title.range(of: word, options: Self.options, range: rest) {
            if found.lowerBound == title.startIndex { return .wordStart }
            let before = title[title.index(before: found.lowerBound)]
            if !before.isLetter, !before.isNumber { return .wordStart }
            isInside = true
            rest = title.index(after: found.lowerBound)..<title.endIndex
        }
        return isInside ? .inside : nil
    }
}
