import OrganaiserCore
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
                    .font(.callout)
                    .foregroundStyle(.red)
            }
            Section("Project") {
                HStack {
                    TextField("Project key", text: $model.newKey)
                        .onSubmit { _Concurrency.Task { await model.changeKey() } }
                    Button("Change Key") { _Concurrency.Task { await model.changeKey() } }
                        .disabled(model.newKey.uppercased() == model.projectKey)
                }
                HStack {
                    TextField("Name", text: $model.newName)
                        .onSubmit { _Concurrency.Task { await model.rename() } }
                    Button("Rename") { _Concurrency.Task { await model.rename() } }
                        .disabled(model.newName == model.details?.project.name)
                }
            }
            Section("Tasks") {
                HStack {
                    TextField("New Task in \(model.projectKey)", text: $model.newTaskTitle)
                        .onSubmit { _Concurrency.Task { await model.createTask() } }
                    Button("Add Task") { _Concurrency.Task { await model.createTask() } }
                }
                if let details = model.details {
                    if details.tasks.isEmpty {
                        Text("No Tasks in this Project yet.").foregroundStyle(.secondary)
                    }
                    ForEach(details.tasks) { task in
                        HStack(alignment: .firstTextBaseline) {
                            Text(task.key.description)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                            Text(task.title)
                            Spacer()
                            Text(details.status(of: task)?.name ?? "")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section("Notes") {
                if let details = model.details {
                    if details.notes.isEmpty {
                        Text("No Notes in this Project yet.").foregroundStyle(.secondary)
                    }
                    ForEach(details.notes) { note in
                        NavigationLink(value: NoteRoute(id: note.id)) {
                            NoteRow(note: note, project: nil)
                        }
                    }
                }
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
        .navigationDestination(for: NoteRoute.self) { route in
            NoteView(commands: commands, noteID: route.id)
        }
        .task {
            await model.refresh()
            await model.followUpdates()
        }
    }
}
