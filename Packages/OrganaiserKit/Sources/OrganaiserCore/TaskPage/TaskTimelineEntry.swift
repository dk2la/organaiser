import Foundation

/// A line of the timeline as the Task page shows it.
///
/// Every Comment stands out. The changes between two Comments fold up when there are many of them, so that they do
/// not push the Comments apart: only the last ones show, and a click shows the rest.
public enum TaskTimelineEntry: Hashable, Sendable, Identifiable {
    case comment(TimelineItem)
    /// A change. The same one made several times in a row by the same Actor is one line, with the last time.
    case change(TimelineItem, count: Int)
    /// So many changes that are folded up here.
    case folded(id: UUID, count: Int)

    public var id: UUID {
        switch self {
        case .comment(let item), .change(let item, _): item.id
        case .folded(let id, _): id
        }
    }

    /// The most changes in a row that show without folding, and how many of the last show when they fold.
    private static let mostChanges = 4
    private static let changesAfterFold = 2

    /// - Parameter unfolded: the ids of the folds the user has opened.
    static func entries(of timeline: TaskTimeline, unfolded: Set<UUID>) -> [TaskTimelineEntry] {
        var entries: [TaskTimelineEntry] = []
        var run: [TaskTimelineEntry] = []
        // How the Task began stays in sight.
        var begins = timeline.omitted == 0

        func endRun() {
            defer { run = [] }
            let start = begins ? 1 : 0
            begins = false
            guard run.count > mostChanges + start, !unfolded.contains(run[start].id) else { return entries += run }
            let hidden = run[start..<(run.count - changesAfterFold)]
            entries += run[..<start] + [.folded(id: run[start].id, count: hidden.count)] + run.suffix(changesAfterFold)
        }

        for item in timeline.items {
            switch item.kind {
            case .comment:
                endRun()
                entries.append(.comment(item))
            case .change:
                if case .change(let last, let count)? = run.last, last.text == item.text, last.actor == item.actor {
                    run[run.count - 1] = .change(item, count: count + 1)
                } else {
                    run.append(.change(item, count: 1))
                }
            }
        }
        endRun()
        return entries
    }
}
