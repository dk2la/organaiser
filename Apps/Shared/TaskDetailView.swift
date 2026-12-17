import OrganaiserCore
import SwiftUI

/// Edits one Task: title, description, Project, priority, Status, Deadline and Planned date, saved with
/// Save; its Checklist items, whose changes are saved at once; and its scheduled Events (Schedule).
/// Moving it to another Project gives it a new Task key; the old one stays valid as an alias.
struct TaskDetailView: View {
    @State private var model: TaskDetailModel
    @Environment(\.dismiss) private var dismiss
    /// The Capture this Task was created from, if any.
    @State private var captureSource: Capture?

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
                    if let note = model.details?.note {
                        LabeledContent("From Note") {
                            Label(note.title, systemImage: "note.text")
                        }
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
                ChecklistSection(model: model)
                TaskEventsSection(model: model, commands: model.commands)
                if let captureSource {
                    CaptureSourceSection(source: captureSource)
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
            .task { captureSource = await CaptureSourceSection.source(of: model.taskID, commands: model.commands) }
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
        .frame(minWidth: 420, minHeight: 580)
        #endif
        .task { await model.load() }
    }
}

/// The Task's Checklist items: tick, edit in place, reorder (drag, or Move Up/Down in the context menu),
/// remove, or promote one to its own Task.
private struct ChecklistSection: View {
    @Bindable var model: TaskDetailModel

    var body: some View {
        Section {
            ForEach(model.checklist) { item in
                ChecklistItemRow(item: item, model: model)
            }
            .onMove { source, destination in
                _Concurrency.Task { await model.move(fromOffsets: source, toOffset: destination) }
            }
            HStack {
                TextField("Add a Checklist item", text: $model.newChecklistItemTitle)
                    .onSubmit { _Concurrency.Task { await model.addChecklistItem() } }
                Button("Add", systemImage: "plus.circle.fill") {
                    _Concurrency.Task { await model.addChecklistItem() }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .disabled(model.newChecklistItemTitle.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        } header: {
            HStack {
                Text("Checklist")
                Spacer()
                if let progress = model.details?.task.checklistProgress {
                    Text(progress.description).monospacedDigit()
                }
            }
        } footer: {
            if let key = model.lastPromotedTaskKey {
                Text("Promoted to Task \(key) in Backlog.")
            }
        }
    }
}

private struct ChecklistItemRow: View {
    let item: ChecklistItem
    let model: TaskDetailModel
    @State private var title: String

    init(item: ChecklistItem, model: TaskDetailModel) {
        self.item = item
        self.model = model
        _title = State(initialValue: item.title)
    }

    var body: some View {
        HStack {
            Button(item.isDone ? "Untick" : "Tick", systemImage: item.isDone ? "checkmark.circle.fill" : "circle") {
                _Concurrency.Task { await model.setDone(item, !item.isDone) }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .foregroundStyle(item.isDone ? Color.accentColor : .secondary)
            TextField("Checklist item", text: $title)
                .strikethrough(item.isDone)
                .foregroundStyle(item.isDone ? .secondary : .primary)
                .onSubmit { commitTitle() }
        }
        .onChange(of: item.title) { _, newValue in title = newValue }
        .contextMenu { actions }
        #if os(iOS)
        .swipeActions(edge: .trailing) {
            Button("Remove", systemImage: "trash", role: .destructive) {
                _Concurrency.Task { await model.remove(item) }
            }
            Button("Promote to Task", systemImage: "arrow.up.forward.square") {
                _Concurrency.Task { await model.promote(item) }
            }
        }
        #endif
    }

    @ViewBuilder private var actions: some View {
        Button("Promote to Task", systemImage: "arrow.up.forward.square") {
            _Concurrency.Task { await model.promote(item) }
        }
        let index = model.checklist.firstIndex(of: item) ?? 0
        Button("Move Up", systemImage: "arrow.up") {
            _Concurrency.Task { await model.move(item, to: index - 1) }
        }
        .disabled(index == 0)
        Button("Move Down", systemImage: "arrow.down") {
            _Concurrency.Task { await model.move(item, to: index + 1) }
        }
        .disabled(index == model.checklist.count - 1)
        Divider()
        Button("Remove", systemImage: "trash", role: .destructive) {
            _Concurrency.Task { await model.remove(item) }
        }
    }

    private func commitTitle() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            title = item.title
            return
        }
        _Concurrency.Task { await model.rename(item, to: title) }
    }
}
