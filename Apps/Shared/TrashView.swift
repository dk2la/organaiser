import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// Trash: deleted Tasks, Notes and Projects, most recently deleted first. What it does is decided in `TrashModel`.
struct TrashView: View {
    @State private var model: TrashModel

    init(commands: CommandLayer) {
        _model = State(initialValue: TrashModel(commands: commands))
    }

    var body: some View {
        VStack(spacing: 0) {
            if let message = model.errorMessage { ErrorBanner(message: message) }
            entries
        }
        .overlay {
            if model.entries.isEmpty {
                EmptyMessage("Trash is empty. Deleted Tasks, Notes and Projects stay here for you to restore.")
            }
        }
        .screenBar(Area.trash.title) {
            Button("Empty Trash") { model.question = .everything }
                #if os(macOS)
                .buttonStyle(AppButtonStyle(isQuiet: true))
                #endif
                .disabled(model.entries.isEmpty)
        }
        .confirmationDialog(
            question.title, isPresented: Binding { model.question != nil } set: { if !$0 { model.question = nil } },
            presenting: model.question
        ) { question in
            Button(question.answer, role: .destructive) { _Concurrency.Task { await model.confirm(question) } }
        } message: {
            Text($0.message)
        }
        .offersActions(of: model)
        .task {
            await model.refresh()
            await model.followUpdates()
        }
    }

    private var question: TrashModel.Question { model.question ?? .everything }

    @ViewBuilder private var entries: some View {
        #if os(macOS)
        RowList(items: model.entries, highlighted: model.highlighted?.id) { entry in
            TrashRow(
                row: TrashRowContent(entry), isHighlighted: entry.id == model.highlighted?.id,
                highlight: { model.highlight(entry) }, restore: { restore(entry) }, delete: { delete(entry) }
            )
            .contextMenu { menu(for: entry) }
        }
        #else
        List(model.entries) { entry in
            TrashEntryRow(row: TrashRowContent(entry))
                .swipeActions(edge: .trailing) {
                    Button("Delete Permanently", role: .destructive) { delete(entry) }
                }
                .swipeActions(edge: .leading) {
                    Button("Restore") { restore(entry) }
                        .tint(ColorRole.accent.color)
                }
                .contextMenu { menu(for: entry) }
        }
        .listStyle(.plain)
        #endif
    }

    @ViewBuilder
    private func menu(for entry: TrashEntry) -> some View {
        Button("Restore") { restore(entry) }
        Button("Delete Permanently…", role: .destructive) { delete(entry) }
    }

    private func delete(_ entry: TrashEntry) { model.question = .item(entry) }

    private func restore(_ entry: TrashEntry) {
        _Concurrency.Task { await model.restore(entry) }
    }
}

private extension TrashModel.Question {
    var title: String {
        switch self {
        case .item: "Delete permanently?"
        case .everything: "Empty Trash?"
        }
    }

    var answer: String {
        switch self {
        case .item: "Delete Permanently"
        case .everything: "Empty Trash"
        }
    }

    var message: String {
        switch self {
        case .item(let entry) where entry.kind == .project:
            "\(entry.readableName) and its Tasks and Notes are deleted permanently."
        case .item(let entry): "\(entry.readableName) is deleted permanently."
        case .everything:
            "Everything in Trash is deleted permanently. You can still undo it from the Activity log."
        }
    }
}

private extension TrashRowContent {
    var deleted: String { "Deleted \(deletedAt.formatted(.dateTime.day().month().hour().minute()))" }
}

#if os(macOS)
/// One item: its type as an icon, the Task key, the title with what it belonged to or came with, and when it was
/// deleted.
private struct TrashRow: View {
    let row: TrashRowContent
    let isHighlighted: Bool
    let highlight: () -> Void
    let restore: () -> Void
    let delete: () -> Void

    var body: some View {
        ListRow(isHighlighted: isHighlighted, highlight: highlight) {
            AppIcon(row.systemImage)
                .foregroundStyle(ColorRole.textSecondary.color)
                .help(row.typeName)
            HStack(alignment: .firstTextBaseline, spacing: Spacing.mediumPlus) {
                secondary(row.key ?? "").frame(width: 62, alignment: .leading)
                Text(row.title)
                if let context = row.context { secondary(context) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !isHighlighted { secondary(row.deleted).monospacedDigit() }
        } buttons: {
            Button("Restore", action: restore)
                .buttonStyle(AppButtonStyle(isQuiet: true))
                .help(AppAction.restore.tooltip)
            IconButton(
                "Delete Permanently", systemImage: "trash", help: AppAction.deletePermanently.tooltip, action: delete)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([row.typeName, row.key, row.title, row.context, row.deleted].compactMap(\.self)
            .joined(separator: ", "))
        .accessibilityAddTraits(isHighlighted ? .isSelected : [])
        .accessibilityAction(named: "Restore", restore)
        .accessibilityAction(named: "Delete Permanently", delete)
    }

    private func secondary(_ text: String) -> some View {
        Text(text)
            .font(TextRole.callout.font)
            .foregroundStyle(ColorRole.textSecondary.color)
    }
}
#else
/// One item in Trash on the iPhone: its type, key and title, then context and deletion time.
private struct TrashEntryRow: View {
    let row: TrashRowContent

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
            AppIcon(row.systemImage)
                .foregroundStyle(ColorRole.textSecondary.color)
            VStack(alignment: .leading, spacing: Spacing.tiny) {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                    if let key = row.key { TaskKeyLabel(key) }
                    Text(row.title).lineLimit(1)
                }
                Text([row.typeName, row.context, row.deleted].compactMap(\.self).joined(separator: " · "))
                    .font(TextRole.caption.font)
                    .foregroundStyle(ColorRole.textSecondary.color)
            }
        }
        .padding(.vertical, Spacing.tiny)
        .accessibilityElement(children: .combine)
    }
}
#endif
