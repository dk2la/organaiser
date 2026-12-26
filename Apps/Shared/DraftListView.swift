import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The drafts, the one changed last first: open one to finish it, or delete it.
struct DraftListView: View {
    @State private var model: DraftListModel
    /// Opens the draft in the dialog for a new Task.
    private let open: (SavedDraft) -> Void

    init(commands: CommandLayer, open: @escaping (SavedDraft) -> Void) {
        _model = State(initialValue: DraftListModel(commands: commands))
        self.open = open
    }

    var body: some View {
        VStack(spacing: 0) {
            if let message = model.errorMessage { ErrorBanner(message: message) }
            list
        }
        .overlay {
            if model.drafts.isEmpty {
                EmptyMessage("A Task you save as a draft waits here, on all your devices, until you create it.")
            }
        }
        .screenBar("Drafts")
        .task {
            await model.refresh()
            await model.followUpdates()
        }
    }

    @ViewBuilder private var list: some View {
        #if os(macOS)
        RowList(items: model.drafts, highlighted: nil) { draft in
            ListRow(isHighlighted: false, highlight: { open(draft) }, content: {
                DraftLine(content: DraftRowContent(draft))
            }, buttons: {
                IconButton(
                    "Delete draft", systemImage: "trash", help: "Delete the draft. The Activity log can bring it back."
                ) { delete(draft) }
            })
            .contextMenu { menu(for: draft) }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { open(draft) }
        }
        #else
        List(model.drafts) { draft in
            DraftRow(content: DraftRowContent(draft), open: { open(draft) })
                .listRowSeparator(draft.id == model.drafts.first?.id ? .hidden : .automatic, edges: .top)
                .swipeActions(edge: .trailing) {
                    Button("Delete", systemImage: "trash", role: .destructive) { delete(draft) }
                }
                .contextMenu { menu(for: draft) }
        }
        .listStyle(.plain)
        #endif
    }

    @ViewBuilder
    private func menu(for draft: SavedDraft) -> some View {
        Button("Open") { open(draft) }
        Button("Delete Draft", role: .destructive) { delete(draft) }
    }

    private func delete(_ draft: SavedDraft) {
        _Concurrency.Task { await model.delete(draft.id) }
    }
}

#if os(macOS)
/// A draft in one line: the title, the start of its description, its Project and when it was changed.
private struct DraftLine: View {
    let content: DraftRowContent

    var body: some View {
        AppIcon("square.and.pencil").foregroundStyle(ColorRole.textSecondary.color)
        Text(content.title).foregroundStyle(ColorRole.text.color).layoutPriority(1)
        Group {
            Text(content.detail ?? "")
            Spacer(minLength: Spacing.medium)
            if let leftOut = content.leftOut {
                Text(leftOut)
                    .foregroundStyle(ColorRole.pillDueSoonText.color)
                    .help("It is gone or belongs to another Project.")
            }
            if let key = content.projectKey { Text(key) }
            Text(content.changedAt, format: .dateTime.day().month().hour().minute())
                .monospacedDigit()
                .fixedSize()
        }
        .font(TextRole.callout.font)
        .foregroundStyle(ColorRole.textSecondary.color)
    }
}
#else
private struct DraftRow: View {
    let content: DraftRowContent
    let open: () -> Void

    var body: some View {
        Button(action: open) { text }
            .buttonStyle(.plain)
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: Spacing.tiny) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                Text(content.title)
                    .font(TrackerMetrics.current.titleFont.font)
                    .foregroundStyle(ColorRole.text.color)
                    .lineLimit(2)  // The narrow screen would cut off most titles after one.
                Spacer(minLength: Spacing.medium)
                if let key = content.projectKey { TaskKeyLabel(key) }
                Text(content.changedAt, format: .dateTime.day().month().hour().minute())
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
            }
            if let detail = content.detail { Text(detail).lineLimit(1) }
            if let leftOut = content.leftOut {
                Label(leftOut, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(ColorRole.pillDueSoonText.color)
                    .help("It is gone or belongs to another Project.")
            }
        }
        .font(TrackerMetrics.current.valueFont.font)
        .foregroundStyle(ColorRole.trackerTextSecondary.color)
        .padding(.vertical, Spacing.small)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
#endif
