import OrganaiserCore
import SwiftUI

/// Edits one Task: title, description, Project, priority, Status, Deadline and Planned date.
/// Moving it to another Project gives it a new Task key; the old one stays valid as an alias.
struct TaskDetailView: View {
    @State private var model: TaskDetailModel
    @Environment(\.dismiss) private var dismiss

    init(commands: CommandLayer, taskID: UUID) {
        _model = State(initialValue: TaskDetailModel(commands: commands, taskID: taskID))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Title", text: $model.title)
                    TextField("Description", text: $model.descriptionText, axis: .vertical)
                        .lineLimit(3...10)
                }
                Section {
                    Picker("Project", selection: $model.projectID) {
                        Text("None").tag(Project.ID?.none)
                        ForEach(model.projects) { project in
                            Text("\(project.name) (\(project.key))").tag(Optional(project.id))
                        }
                    }
                    if let aliases = model.aliasesText {
                        LabeledContent("Earlier keys", value: aliases)
                    }
                }
                Section {
                    Picker("Status", selection: $model.statusID) {
                        ForEach(model.statuses) { status in
                            Text(status.name).tag(Optional(status.id))
                        }
                    }
                    Picker("Priority", selection: $model.priority) {
                        Text("None").tag(Priority?.none)
                        ForEach(Priority.allCases, id: \.self) { priority in
                            Text(priority.name).tag(Optional(priority))
                        }
                    }
                    Toggle("Deadline", isOn: $model.hasDeadline)
                    if model.hasDeadline {
                        DatePicker("Deadline day", selection: $model.deadlineDate, displayedComponents: .date)
                    }
                    Toggle("Planned date", isOn: $model.hasPlannedDate)
                    if model.hasPlannedDate {
                        DatePicker("Planned day", selection: $model.plannedDate, displayedComponents: .date)
                    }
                }
                if let message = model.errorMessage {
                    Text(message).foregroundStyle(.red)
                }
                Section {
                    Button("Delete Task", role: .destructive) {
                        _Concurrency.Task {
                            if await model.delete() { dismiss() }
                        }
                    }
                    .disabled(model.details == nil)
                } footer: {
                    Text("Deleted Tasks go to Trash, where you can restore them.")
                }
            }
            .formStyle(.grouped)
            .navigationTitle(model.details?.task.key.description ?? "Task")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        _Concurrency.Task {
                            if await model.save() { dismiss() }
                        }
                    }
                    .disabled(model.details == nil)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 380)
        #endif
        .task { await model.load() }
    }
}
