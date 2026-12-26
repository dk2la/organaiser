import Foundation

/// Finds Tasks while the user types, for the command palette: few, and the likeliest first. Of equal ones open Tasks
/// come first, then the one changed last. It is not in the catalog: Agents use `SearchTasks`, which gives every Task
/// that fits.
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
        let readings = TypedText.readings(of: text.trimmed)
        guard readings.contains(where: { !$0.isEmpty }) else { return QuickSearchResult() }
        // The same lookup as for commands: the Task that holds the key now, then one that had it earlier.
        let withKey = readings.lazy.filter { $0.contains("-") }.compactMap { try? state.task(referencedBy: $0) }.first
        let patterns = readings.map(QuickSearchPattern.init)
        let texts = context.searchTexts
        var found: [Match] = []
        for task in state.tasks.values where !task.isInTrash && task.id != withKey?.id {
            if let rank = patterns.compactMap({ $0.rank(of: task, with: texts) }).min() {
                found.append(Match(task: task, rank: rank, isClosed: task.closedAt != nil))
            }
        }
        let recency = LastChangedFirst(state)
        let first = found.first(limit) { lhs, rhs in
            if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
            if lhs.isClosed != rhs.isClosed { return rhs.isClosed }
            return recency.isBefore(lhs.task, rhs.task)
        }
        return QuickSearchResult(
            withKey: withKey.flatMap { Self.result($0, in: state) },
            others: first.compactMap { Self.result($0.task, in: state) })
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
    let start: FoldedText
    let words: [FoldedText]
    /// "ORG-1" also finds ORG-12: the Project key and the first digits.
    let keyStart: (prefix: String, digits: String)?
    let number: Int?

    init(_ text: String) {
        self.text = text
        start = FoldedText(text)
        words = text.split(whereSeparator: \.isWhitespace).map { FoldedText(String($0)) }
        let parts = text.uppercased().split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        keyStart = parts.count == 2 && parts[1].allSatisfy(\.isNumber) ? (parts[0], parts[1]) : nil
        number = Int(text)
    }

    func rank(of task: Task, with texts: SearchTexts) -> QuickSearchRank? {
        if let number, task.key.number == number { return .key }
        if let keyStart, task.allKeys.contains(where: {
            $0.prefix == keyStart.prefix && String($0.number).hasPrefix(keyStart.digits)
        }) { return .key }
        let texts = texts.texts(of: task)
        if texts.title.starts(with: start) { return .titleStart }
        var rank = QuickSearchRank.titleWords
        for word in words {
            switch texts.title.place(of: word) {
            case .wordStart: break
            case .inside: rank = max(rank, .title)
            case nil:
                // Only what the title lacks is looked for further: that is what takes time.
                guard texts.body?.contains(word) ?? false || (word.text.contains("-") && task.hasKey(in: [word.text]))
                else { return nil }
                rank = .description
            }
        }
        return rank
    }
}
