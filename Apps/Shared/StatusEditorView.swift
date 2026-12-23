import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The Statuses of a Project, or of the Tasks without a Project, by category. The Mac edits them: add, rename,
/// reorder, recategorize and delete; the only Status of a category can only be renamed. The iPhone only shows them.
struct StatusEditorView: View {
    @State private var model: StatusEditorModel
    @Environment(\.dismiss) private var dismiss

    /// `projectID` is the Project to show first; nil for the Tasks without a Project.
    init(commands: CommandLayer, projectID: Project.ID?) {
        _model = State(initialValue: StatusEditorModel(commands: commands, projectID: projectID))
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
                    Picker("Statuses of", selection: $model.projectID) {
                        Text("Tasks without a Project").tag(Project.ID?.none)
                        ForEach(model.projects) { project in
                            Text("\(project.name) (\(project.key))").tag(Optional(project.id))
                        }
                    }
                } footer: {
                    Text("Each Project has its own Statuses, and so do the Tasks without a Project.")
                }
                ForEach(StatusCategory.allCases, id: \.self) { category in
                    Section {
                        ForEach(model.statuses(in: category)) { status in
                            #if os(macOS)
                            StatusRow(status: status, model: model)
                            #else
                            Text(status.name)
                            #endif
                        }
                    } header: {
                        SectionHeader(category.name)
                    }
                }
                #if os(macOS)
                newStatus
                #endif
            }
            .formStyle(.grouped)
            .navigationTitle("Statuses")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task(id: model.projectID) { await model.refresh() }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 420)
        #endif
    }

    #if os(macOS)
    private var newStatus: some View {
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
                "Every category keeps at least one Status. "
                    + "Deleting a Status moves its Tasks to the first other Status of its category."
            )
        }
    }
    #endif
}

#if os(macOS)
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
#endif
