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
        List {
            if let message = model.errorMessage {
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
            }
            ForEach(model.entries) { entry in
                TrashEntryRow(
                    entry: entry,
                    restore: { _Concurrency.Task { await model.restore(entry) } },
                    delete: { confirmingDelete = entry }
                )
                .swipeActions(edge: .trailing) {
                    Button("Delete Permanently", role: .destructive) { confirmingDelete = entry }
                }
                .swipeActions(edge: .leading) {
                    Button("Restore") { _Concurrency.Task { await model.restore(entry) } }
                        .tint(.blue)
                }
                .contextMenu {
                    Button("Restore") { _Concurrency.Task { await model.restore(entry) } }
                    Button("Delete Permanently", role: .destructive) { confirmingDelete = entry }
                }
            }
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
        .navigationTitle(Area.trash.title)
        .toolbar {
            ToolbarItem {
                Button("Empty Trash", role: .destructive) { isConfirmingEmpty = true }
                    .disabled(model.entries.isEmpty)
            }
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

/// One item in Trash: its kind, title, key and when it was deleted.
private struct TrashEntryRow: View {
    let entry: TrashEntry
    let restore: () -> Void
    let delete: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            let row = TrashRowContent(entry)
            Image(systemName: row.systemImage)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title)
                HStack(spacing: 6) {
                    Text([row.key.map { "\(row.typeName) \($0)" } ?? row.typeName, row.context]
                        .compactMap { $0 }.joined(separator: " · "))
                    Text("Deleted \(entry.deletedAt, format: .dateTime.day().month().hour().minute())")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            #if os(macOS)
            Button("Restore", action: restore)
                .buttonStyle(.borderless)
            Button("Delete Permanently", action: delete)
                .buttonStyle(.borderless)
                .foregroundStyle(.red)
            #endif
        }
        .padding(.vertical, 2)
    }
}
