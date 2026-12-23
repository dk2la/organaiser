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
            List(model.drafts) { draft in
                DraftRow(content: DraftRowContent(draft), open: { open(draft) }, delete: { delete(draft) })
                    #if !os(macOS)
                    .listRowSeparator(draft.id == model.drafts.first?.id ? .hidden : .automatic, edges: .top)
                    #endif
                    .swipeActions(edge: .trailing) {
                        Button("Delete", systemImage: "trash", role: .destructive) { delete(draft) }
                    }
                    .contextMenu {
                        Button("Open") { open(draft) }
                        Button("Delete Draft", role: .destructive) { delete(draft) }
                    }
            }
            #if os(macOS)
            .listStyle(.inset)
            #else
            .listStyle(.plain)
            #endif
        }
        .overlay {
            if model.drafts.isEmpty {
                ContentUnavailableView(
                    "No drafts", systemImage: "square.and.pencil",
                    description: Text(
                        "A Task you save as a draft waits here, on all your devices, until you create it."))
            }
        }
        .navigationTitle("Drafts")
        .task {
            await model.refresh()
            await model.followUpdates()
        }
    }

    private func delete(_ draft: SavedDraft) {
        _Concurrency.Task { await model.delete(draft.id) }
    }
}

private struct DraftRow: View {
    let content: DraftRowContent
    let open: () -> Void
    let delete: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: Spacing.medium) {
            Button(action: open) { text }
                .buttonStyle(.plain)
            #if os(macOS)
            Button(action: delete) { TaskPropertyIconView(.symbol("trash")) }
                .buttonStyle(TrackerButtonStyle())
                .opacity(isHovered ? 1 : 0)
                .accessibilityLabel("Delete draft")
                .help("Delete the draft. The Activity log can bring it back.")
            #endif
        }
        .onHover { isHovered = $0 }
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
    }

    /// The narrow iPhone would cut off most titles after one.
    private static var titleLines: Int {
        #if os(macOS)
        1
        #else
        2
        #endif
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: Spacing.tiny) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                Text(content.title)
                    .font(TrackerMetrics.current.titleFont.font)
                    .foregroundStyle(ColorRole.text.color)
                    .lineLimit(Self.titleLines)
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
