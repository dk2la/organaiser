import OrganaiserDesign
import SwiftUI

/// The heading of a part of the Task page, with a number that belongs to it, e.g. "2/5".
struct TaskPageSectionTitle: View {
    private let title: String
    private let detail: String?

    init(_ title: String, detail: String? = nil) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        HStack(spacing: Spacing.medium) {
            Text(title)
                .font(TrackerMetrics.current.headerFont.font)
                .foregroundStyle(ColorRole.text.color)
                .accessibilityAddTraits(.isHeader)
            if let detail {
                Text(detail)
                    .font(TrackerMetrics.current.keyFont.font)
                    .monospacedDigit()
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
            }
        }
        .padding(.bottom, Spacing.small)
    }
}

/// A line of a list on the Task page: something to tick, the content and, behind a button and the right click, what
/// else can be done with it.
struct TaskPageItemRow<Mark: View, Content: View, Actions: View>: View {
    @ViewBuilder let mark: Mark
    @ViewBuilder let content: Content
    @ViewBuilder let actions: Actions
    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: TrackerMetrics.current.iconSpacing) {
            mark
            content
            TaskPageMoreMenu(isShown: isHovered) { actions }
        }
        .font(TrackerMetrics.current.titleFont.font)
        .padding(.vertical, Spacing.small)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .contextMenu { actions }
    }
}

/// The "…" of a line. On the Mac it shows only while the pointer is over the line.
struct TaskPageMoreMenu<Actions: View>: View {
    let isShown: Bool
    @ViewBuilder let actions: Actions

    var body: some View {
        Menu("Actions", systemImage: "ellipsis") { actions }
            .labelStyle(.iconOnly)
            .menuIndicator(.hidden)
            .fixedSize()
            #if os(macOS)
            .menuStyle(.borderlessButton)
            .opacity(isShown ? 1 : 0)
            #else
            .foregroundStyle(ColorRole.trackerTextSecondary.color)
            #endif
    }
}
