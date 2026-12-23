import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// One Project: its name and Project key (both editable), a field to create a Task in it,
/// its Tasks with their Status, and its Notes. Changing the key re-keys the Tasks; their old keys stay aliases.
struct ProjectView: View {
    @State private var model: ProjectModel
    private let commands: CommandLayer
    @Environment(\.dismiss) private var dismiss
    @State private var isConfirmingDelete = false

    init(commands: CommandLayer, projectKey: String) {
        self.commands = commands
        _model = State(initialValue: ProjectModel(commands: commands, projectKey: projectKey))
    }

    var body: some View {
        List {
            if let message = model.errorMessage {
                Text(message)
                    .font(TextRole.callout.font)
                    .foregroundStyle(ColorRole.danger.color)
            }
            Section {
                FieldRow("Name") {
                    HStack {
                        TextField("Name", text: $model.newName)
                            .labelsHidden()
                            .onSubmit { _Concurrency.Task { await model.rename() } }
                        Button("Rename") { _Concurrency.Task { await model.rename() } }
                            .disabled(model.newName == model.details?.project.name)
                    }
                }
                FieldRow(
                    "Project key",
                    hint: "Changing the key gives every Task of this Project a new Task key; "
                        + "the old keys stay as aliases."
                ) {
                    HStack {
                        TextField("Project key", text: $model.newKey)
                            .labelsHidden()
                            .font(TextRole.taskKey.font)
                            .autocorrectionDisabled()
                            #if os(iOS)
                            .textInputAutocapitalization(.characters)
                            #endif
                            .onSubmit { _Concurrency.Task { await model.changeKey() } }
                        Button("Change Key") { _Concurrency.Task { await model.changeKey() } }
                            .disabled(model.newKey.uppercased() == model.projectKey)
                    }
                }
            } header: {
                SectionHeader("Project")
            }
            Section {
                HStack {
                    TextField("New Task in \(model.projectKey)", text: $model.newTaskTitle)
                        .onSubmit { _Concurrency.Task { await model.createTask() } }
                    Button("Add Task") { _Concurrency.Task { await model.createTask() } }
                }
                if let details = model.details {
                    if details.tasks.isEmpty {
                        Text("No Tasks in this Project yet.").foregroundStyle(ColorRole.textSecondary.color)
                    }
                    ForEach(details.tasks) { task in
                        HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                            TaskKeyLabel(task.key.description)
                            Text(task.title)
                            Spacer(minLength: Spacing.xSmall)
                            if let status = details.status(of: task) {
                                Pill(PillContent.status(status))
                            }
                        }
                    }
                }
            } header: {
                SectionHeader("Tasks", trailing: model.details.map { "\($0.tasks.count)" })
            }
            Section {
                if let details = model.details {
                    if details.notes.isEmpty {
                        Text("No Notes in this Project yet.").foregroundStyle(ColorRole.textSecondary.color)
                    }
                    ForEach(details.notes) { note in
                        NavigationLink(value: AppRoute.note(note.id)) {
                            NoteRow(note: note, project: nil)
                        }
                    }
                }
            } header: {
                SectionHeader("Notes")
            }
        }
        .navigationTitle(model.details?.project.name ?? model.projectKey)
        .toolbar {
            ToolbarItem {
                Button("Delete Project", systemImage: "trash", role: .destructive) { isConfirmingDelete = true }
                    .disabled(model.details == nil)
            }
        }
        .confirmationDialog("Delete Project \(model.projectKey)?", isPresented: $isConfirmingDelete) {
            Button("Delete Project", role: .destructive) {
                _Concurrency.Task {
                    if await model.delete() { dismiss() }
                }
            }
        } message: {
            Text("The Project, its Tasks and its Notes go to Trash. Restoring the Project brings them all back.")
        }
        #if os(iOS)
        .navigationDestination(for: AppRoute.self) { route in
            if case .note(let id) = route { NoteView(commands: commands, noteID: id) }
        }
        #endif
        .task {
            await model.refresh()
            await model.followUpdates()
        }
    }
}
