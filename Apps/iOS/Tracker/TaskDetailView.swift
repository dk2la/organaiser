import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// How the Task detail is shown.
enum TaskDetailPresentation {
    /// A sheet with Cancel and Save (opened from a Note, an Event or a Task link).
    case sheet
    /// Pushed onto the iPhone Tracker's navigation stack, with Save in the navigation bar.
    case pushed
}

/// Edits one Task: title, description, Project, priority, Status, Deadline and Planned date, saved with
/// Save; its Checklist items, whose changes are saved at once; and its scheduled Events (Schedule).
/// Moving it to another Project gives it a new Task key; the old one stays valid as an alias.
///
/// The iPhone's own Task screen until it gets the Task page of the Mac (#88).
struct TaskDetailView: View {
    @State private var model: TaskDetailModel
    @Environment(\.dismiss) private var dismiss
    private let presentation: TaskDetailPresentation

    init(commands: CommandLayer, taskID: UUID, presentation: TaskDetailPresentation = .sheet) {
        _model = State(initialValue: TaskDetailModel(commands: commands, taskID: taskID))
        self.presentation = presentation
    }

    var body: some View {
        Group {
            switch presentation {
            case .sheet:
                NavigationStack {
                    content
                        .navigationTitle(model.details?.task.key.description ?? "Task")
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Cancel") { dismiss() }
                            }
                            ToolbarItem(placement: .confirmationAction) { saveButton }
                        }
                }
            case .pushed:
                content
                    .navigationTitle(model.details?.task.key.description ?? "Task")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { saveButton }
                    }
            }
        }
        .onChange(of: model.projectID) { _Concurrency.Task { await model.chosenProjectChanged() } }
        .task {
            await model.load()
            await model.loadCaptureSource()
        }
    }

    private var content: some View {
        PhoneTaskDetail(model: model, delete: { delete() })
    }

    private var saveButton: some View {
        Button("Save") { save() }
            .disabled(model.details == nil)
    }

    private func save() {
        _Concurrency.Task {
            if await model.save() { dismiss() }
        }
    }

    private func delete() {
        _Concurrency.Task {
            if await model.delete() { dismiss() }
        }
    }
}

/// The prototype's iPhone Task screen: a grouped list with the fields, the Checklist items, the Calendar
/// and where the Task came from.
private struct PhoneTaskDetail: View {
    @Bindable var model: TaskDetailModel
    let delete: () -> Void

    var body: some View {
        Form {
            Section {
                TextField("Title", text: $model.title, axis: .vertical)
                    .font(TextRole.title3.font.weight(.bold))
                TextField("Description", text: $model.descriptionText, axis: .vertical)
                    .lineLimit(3...10)
            } header: {
                if let aliases = model.aliasesText {
                    Text("also \(aliases)").textCase(nil)
                }
            }
            Section {
                Picker("Status", selection: $model.statusID) {
                    ForEach(model.statuses) { status in
                        Text(status.name).tag(Optional(status.id))
                    }
                }
                Picker("Project", selection: $model.projectID) {
                    Text("None").tag(Project.ID?.none)
                    ForEach(model.projects) { project in
                        Text("\(project.name) (\(project.key))").tag(Optional(project.id))
                    }
                }
                Picker("Priority", selection: $model.priority) {
                    Text("None").tag(Priority?.none)
                    ForEach(Priority.allCases, id: \.self) { priority in
                        Text(priority.name).tag(Optional(priority))
                    }
                }
                Toggle(isOn: $model.hasDeadline) { pillLabel("Deadline", pill: deadlinePill) }
                if model.hasDeadline {
                    DatePicker("Deadline day", selection: $model.deadlineDate, displayedComponents: .date)
                }
                Toggle(isOn: $model.hasPlannedDate) { pillLabel("Planned date", pill: plannedPill) }
                if model.hasPlannedDate {
                    DatePicker("Planned day", selection: $model.plannedDate, displayedComponents: .date)
                }
                if let note = model.details?.note {
                    LabeledContent("From Note") {
                        Label(note.title, systemImage: "note.text")
                    }
                }
            } footer: {
                Text("Changing the Project gives the Task a new Task key; the old one stays as an alias.")
            }
            Section {
                ChecklistRows(model: model)
            } header: {
                SectionHeader("Checklist", trailing: model.details?.task.checklistProgress?.description)
            } footer: {
                if let key = model.lastPromotedTaskKey {
                    Text("Promoted to Task \(key) in Backlog.")
                }
            }
            if let issue = model.details?.issue {
                Section { TaskPageIssue(issue: issue) }
            }
            if let links = model.details?.links, !links.isEmpty {
                Section { TaskPagePullRequests(links: links, remove: model.removePullRequest) }
            }
            TaskEventsSection(model: model, commands: model.commands)
            if let captureSource = model.captureSource {
                CaptureSourceSection(source: captureSource)
            }
            if let message = model.errorMessage {
                Text(message).foregroundStyle(ColorRole.danger.color)
            }
            Section {
                Button("Delete Task", role: .destructive, action: delete)
                    .disabled(model.details == nil)
            } footer: {
                Text("Deleted Tasks go to Trash, where you can restore them.")
            }
        }
        .formStyle(.grouped)
    }

    private var isClosed: Bool {
        model.details?.status.category.isClosed ?? false
    }

    /// The saved Deadline as its pill (red when overdue, orange when due soon).
    private var deadlinePill: PillContent? {
        PillContent.deadline(model.details?.task.deadline, isClosed: isClosed, on: .current())
    }

    private var plannedPill: PillContent? {
        PillContent.planned(model.details?.task.plannedDate, isClosed: isClosed, on: .current())
    }

    private func pillLabel(_ title: String, pill: PillContent?) -> some View {
        HStack {
            Text(title)
            Spacer()
            if let pill { Pill(pill) }
        }
    }
}
