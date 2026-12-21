import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// Edits the board's Statuses: add, rename, reorder and delete. Backlog and Done can only be renamed.
struct StatusEditorView: View {
    @State private var model: StatusEditorModel
    @Environment(\.dismiss) private var dismiss

    init(commands: CommandLayer) {
        _model = State(initialValue: StatusEditorModel(commands: commands))
    }

    var body: some View {
        NavigationStack {
            Form {
                if let message = model.errorMessage {
                    Section {
                        Text(message).foregroundStyle(ColorRole.danger.color)
                    }
                }
                Section {
                    ForEach(model.statuses) { status in
                        StatusRow(status: status, model: model)
                    }
                } header: {
                    SectionHeader("Statuses")
                } footer: {
                    Text(
                        "One set of Statuses for all Projects. Backlog stays first. Backlog and Done can be renamed "
                            + "but not deleted. Deleting a Status moves its Tasks to Backlog."
                    )
                }
                Section {
                    HStack {
                        TextField("Name", text: $model.newStatusName)
                            .onSubmit { _Concurrency.Task { await model.createStatus() } }
                        Button("Add Status") { _Concurrency.Task { await model.createStatus() } }
                            .disabled(model.newStatusName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } header: {
                    SectionHeader("New Status")
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Statuses")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await model.refresh() }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 420)
        #endif
    }
}

/// One Status: its name (edited in place) and buttons to move or delete it.
private struct StatusRow: View {
    let status: Status
    let model: StatusEditorModel

    @State private var name = ""

    var body: some View {
        HStack {
            TextField("Name", text: $name)
                .onSubmit(rename)
                .onAppear { name = status.name }
                .onChange(of: status.name) { name = status.name }
            if let role = status.role {
                Pill(role == .backlog ? "Backlog" : "Done", style: role == .done ? .success : .neutral)
                    .help("\(status.name) can be renamed but not deleted")
            }
            Button("Move Up", systemImage: "chevron.up") { _Concurrency.Task { await model.move(status, by: -1) } }
                .disabled(!model.canMove(status, by: -1))
            Button("Move Down", systemImage: "chevron.down") {
                _Concurrency.Task { await model.move(status, by: 1) }
            }
            .disabled(!model.canMove(status, by: 1))
            Button("Delete", systemImage: "trash", role: .destructive) {
                _Concurrency.Task { await model.delete(status) }
            }
            .foregroundStyle(status.role == nil ? ColorRole.danger.color : ColorRole.textTertiary.color)
            .disabled(status.role != nil)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
    }

    private func rename() {
        _Concurrency.Task { await model.rename(status, to: name) }
    }
}
