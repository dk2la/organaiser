import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// Trash: deleted Tasks, Notes and Projects, most recently deleted first, each with Restore and Delete Permanently.
struct TrashView: View {
    @State private var model: TrashModel
    @State private var isConfirmingEmpty = false
    @State private var confirmingDelete: TrashEntry?

    init(commands: CommandLayer) {
        _model = State(initialValue: TrashModel(commands: commands))
    }

    var body: some View {
        VStack(spacing: 0) {
            if let message = model.errorMessage {
                ErrorBanner(message: message)
            }
            entries
        }
        .overlay {
            if model.entries.isEmpty {
                ContentUnavailableView(
                    "Trash is empty",
                    systemImage: Area.trash.systemImage,
                    description: Text("Deleted Tasks, Notes and Projects stay here until you delete them permanently.")
                )
            }
        }
        .screenBar(Area.trash.title) {
            Button("Empty Trash", role: .destructive) { isConfirmingEmpty = true }
                #if os(macOS)
                .buttonStyle(AppButtonStyle(isQuiet: true))
                #endif
                .disabled(model.entries.isEmpty)
        }
        .confirmationDialog("Empty Trash?", isPresented: $isConfirmingEmpty) {
            Button("Empty Trash", role: .destructive) { _Concurrency.Task { await model.emptyTrash() } }
        } message: {
            Text("Everything in Trash is deleted permanently. You can still undo it from the Activity log.")
        }
        .confirmationDialog(
            "Delete permanently?",
            isPresented: Binding(get: { confirmingDelete != nil }, set: { if !$0 { confirmingDelete = nil } }),
            presenting: confirmingDelete
        ) { entry in
            Button("Delete Permanently", role: .destructive) {
                _Concurrency.Task { await model.deletePermanently(entry) }
            }
        } message: { entry in
            Text(entry.kind == .project
                ? "\(entry.readableName) and its Tasks and Notes are deleted permanently."
                : "\(entry.readableName) is deleted permanently.")
        }
        .task {
            await model.refresh()
            await model.followUpdates()
        }
    }
}

extension TrashView {
    @ViewBuilder fileprivate var entries: some View {
        #if os(macOS)
        Table(model.entries) {
            TableColumn("Type") { entry in
                let row = TrashRowContent(entry)
                Label(row.typeName, systemImage: row.systemImage)
                    .foregroundStyle(ColorRole.textSecondary.color)
            }
            .width(min: 70, ideal: 90, max: 110)
            TableColumn("Title") { entry in
                TrashTitle(row: TrashRowContent(entry))
            }
            TableColumn("Deleted") { entry in
                Text(entry.deletedAt, format: .dateTime.day().month().hour().minute())
                    .monospacedDigit()
                    .foregroundStyle(ColorRole.textSecondary.color)
            }
            .width(min: 90, ideal: 110, max: 140)
            TableColumn("") { entry in
                HStack(spacing: Spacing.small) {
                    Button("Restore") { restore(entry) }
                    Button("Delete Permanently") { confirmingDelete = entry }
                        .foregroundStyle(ColorRole.danger.color)
                }
                .controlSize(.small)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 200, ideal: 220)
        }
        .contextMenu(forSelectionType: TrashEntry.ID.self) { ids in
            if let entry = model.entries.first(where: { ids.contains($0.id) }) {
                Button("Restore") { restore(entry) }
                Button("Delete Permanently", role: .destructive) { confirmingDelete = entry }
            }
        }
        #else
        List(model.entries) { entry in
            TrashEntryRow(row: TrashRowContent(entry))
                .swipeActions(edge: .trailing) {
                    Button("Delete Permanently", role: .destructive) { confirmingDelete = entry }
                }
                .swipeActions(edge: .leading) {
                    Button("Restore") { restore(entry) }
                        .tint(.accentColor)
                }
                .contextMenu {
                    Button("Restore") { restore(entry) }
                    Button("Delete Permanently", role: .destructive) { confirmingDelete = entry }
                }
        }
        #endif
    }

    fileprivate func restore(_ entry: TrashEntry) {
        _Concurrency.Task { await model.restore(entry) }
    }
}

/// A Trash item's key (monospace) and title, then what it belonged to or came with.
private struct TrashTitle: View {
    let row: TrashRowContent

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
            if let key = row.key {
                TaskKeyLabel(key)
            }
            Text(row.title).lineLimit(1)
            if let context = row.context {
                Text(context)
                    .foregroundStyle(ColorRole.textSecondary.color)
                    .lineLimit(1)
            }
        }
    }
}

#if os(iOS)
/// One item in Trash on the iPhone: its type symbol, key and title, then type, context and deletion time.
private struct TrashEntryRow: View {
    let row: TrashRowContent

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
            Image(systemName: row.systemImage)
                .foregroundStyle(ColorRole.textSecondary.color)
            VStack(alignment: .leading, spacing: Spacing.tiny) {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.small) {
                    if let key = row.key {
                        TaskKeyLabel(key)
                    }
                    Text(row.title).lineLimit(1)
                }
                Text(detail)
                    .font(TextRole.caption.font)
                    .foregroundStyle(ColorRole.textSecondary.color)
            }
        }
        .padding(.vertical, Spacing.tiny)
    }

    private var detail: String {
        let deleted = "Deleted \(row.deletedAt.formatted(.dateTime.day().month().hour().minute()))"
        return [row.typeName, row.context, deleted].compactMap { $0 }.joined(separator: " · ")
    }
}
#endif
