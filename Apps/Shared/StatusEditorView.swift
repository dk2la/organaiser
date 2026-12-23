import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// Edits the board's Statuses by category: add, rename, reorder, recategorize and delete. The only Status of a
/// category can only be renamed.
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
                ForEach(StatusCategory.allCases, id: \.self) { category in
                    Section {
                        ForEach(model.statuses(in: category)) { status in
                            StatusRow(status: status, model: model)
                        }
                    } header: {
                        SectionHeader(category.name)
                    }
                }
                Section {
                    HStack {
                        TextField("Name", text: $model.newStatusName)
                            .onSubmit { _Concurrency.Task { await model.createStatus() } }
                        Button("Add Status") { _Concurrency.Task { await model.createStatus() } }
                            .disabled(model.newStatusName.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    Picker("Category", selection: $model.newStatusCategory) {
                        ForEach(StatusCategory.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                } header: {
                    SectionHeader("New Status")
                } footer: {
                    Text(
                        "One set of Statuses for all Projects. Every category keeps at least one Status. "
                            + "Deleting a Status moves its Tasks to the first other Status of its category."
                    )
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

/// One Status: its name (edited in place) and buttons to move, recategorize or delete it.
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
            Button("Move Up", systemImage: "chevron.up") { _Concurrency.Task { await model.move(status, by: -1) } }
                .disabled(!model.canMove(status, by: -1))
            Button("Move Down", systemImage: "chevron.down") {
                _Concurrency.Task { await model.move(status, by: 1) }
            }
            .disabled(!model.canMove(status, by: 1))
            Menu("Change Category", systemImage: "tag") {
                ForEach(StatusCategory.allCases.filter { $0 != status.category }, id: \.self) { category in
                    Button(category.name) { _Concurrency.Task { await model.setCategory(of: status, to: category) } }
                }
            }
            .fixedSize()
            .disabled(!model.canLeaveCategory(status))
            Button("Delete", systemImage: "trash", role: .destructive) {
                _Concurrency.Task { await model.delete(status) }
            }
            .foregroundStyle(model.canLeaveCategory(status) ? ColorRole.danger.color : ColorRole.textTertiary.color)
            .disabled(!model.canLeaveCategory(status))
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
    }

    private func rename() {
        _Concurrency.Task { await model.rename(status, to: name) }
    }
}
