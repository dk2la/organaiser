import OrganaiserCore
import SwiftUI

/// Edits one Task: title, description, priority, Status and Deadline; shows its scheduled Events and
/// schedules it.
/// Moving a Task to another Project comes with Task key aliases (#12).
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
                }
                TaskEventsSection(model: model, commands: model.commands)
                if let message = model.errorMessage {
                    Text(message).foregroundStyle(.red)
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
        .frame(minWidth: 420, minHeight: 480)
        #endif
        .task { await model.load() }
    }
}
