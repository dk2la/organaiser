import SwiftUI

/// The entries of a menu used with the keyboard: up to ten in sight, the highlighted one always, and a text when there
/// are none. A pointer that moves highlights the entry below it, and a click chooses that.
struct MenuList<Entry: Identifiable, EntryLabel: View>: View {
    private let entries: [Entry]
    private let highlightedID: Entry.ID?
    private let emptyText: String
    private let rowHeight: CGFloat
    private let isCurrent: (Entry) -> Bool
    private let highlight: (Entry.ID) -> Void
    private let choose: (Entry) -> Void
    private let label: (Entry) -> EntryLabel
    /// Where the pointer was last seen: entries that move under a resting pointer are not highlighted.
    @State private var pointer: CGPoint?

    init(
        _ entries: [Entry], highlightedID: Entry.ID?, emptyText: String, rowHeight: CGFloat,
        isCurrent: @escaping (Entry) -> Bool, highlight: @escaping (Entry.ID) -> Void,
        choose: @escaping (Entry) -> Void, @ViewBuilder label: @escaping (Entry) -> EntryLabel
    ) {
        self.entries = entries
        self.highlightedID = highlightedID
        self.emptyText = emptyText
        self.rowHeight = rowHeight
        self.isCurrent = isCurrent
        self.highlight = highlight
        self.choose = choose
        self.label = label
    }

    var body: some View {
        if entries.isEmpty {
            Text(emptyText)
                .font(TrackerMetrics.current.titleFont.font)
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
                .frame(maxWidth: .infinity, minHeight: rowHeight + 2 * Spacing.xSmall)
        } else {
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(entries) { row($0) }
                    }
                    .padding(Spacing.xSmall)
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: rowHeight * CGFloat(min(entries.count, 10)) + 2 * Spacing.xSmall)
                .onChange(of: highlightedID, initial: true) { _, id in
                    if let id { scroll.scrollTo(id) }
                }
            }
        }
    }

    private func row(_ entry: Entry) -> some View {
        Button { choose(entry) } label: { label(entry) }
            .buttonStyle(.plain)
            .focusable(false)
            .onContinuousHover(coordinateSpace: .global) { phase in
                guard case .active(let location) = phase else { return }
                if let pointer, pointer != location { highlight(entry.id) }
                pointer = location
            }
            .accessibilityAddTraits(isCurrent(entry) ? .isSelected : [])
            .id(entry.id)
    }
}
