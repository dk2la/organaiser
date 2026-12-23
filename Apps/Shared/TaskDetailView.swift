import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// How the Task detail is shown.
enum TaskDetailPresentation {
    /// A sheet with Cancel and Save (opened from a Note, an Event or a Task link).
    case sheet
    /// The Mac Tracker's detail pane next to the board, with Save and a close button in its header.
    case inspector(close: () -> Void)
    /// Pushed onto the iPhone Tracker's navigation stack, with Save in the navigation bar.
    case pushed
}

/// Edits one Task: title, description, Project, priority, Status, Deadline and Planned date, saved with
/// Save; its Checklist items, whose changes are saved at once; and its scheduled Events (Schedule).
/// Moving it to another Project gives it a new Task key; the old one stays valid as an alias.
///
/// The Mac shows the prototype's detail pane (`.detail`: label/value field rows and section headers);
/// the iPhone shows its grouped Task screen.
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
                    content(showsPaneActions: false)
                        .navigationTitle(model.details?.task.key.description ?? "Task")
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Cancel") { dismiss() }
                            }
                            ToolbarItem(placement: .confirmationAction) { saveButton }
                        }
                }
                #if os(macOS)
                .frame(minWidth: 420, minHeight: 580)
                #endif
            case .inspector:
                content(showsPaneActions: true)
            case .pushed:
                content(showsPaneActions: false)
                    .navigationTitle(model.details?.task.key.description ?? "Task")
                    #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                    #endif
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { saveButton }
                    }
            }
        }
        .task {
            await model.load()
            await model.loadCaptureSource()
        }
    }

    @ViewBuilder
    private func content(showsPaneActions: Bool) -> some View {
        #if os(macOS)
        MacTaskDetail(
            model: model,
            save: showsPaneActions ? { save() } : nil,
            close: showsPaneActions ? { close() } : nil,
            delete: { delete() }
        )
        #else
        PhoneTaskDetail(model: model, delete: { delete() })
        #endif
    }

    private var saveButton: some View {
        Button("Save") { save() }
            .disabled(model.details == nil)
    }

    private func save() {
        _Concurrency.Task {
            guard await model.save() else { return }
            if case .inspector = presentation {
                await model.load()  // The pane stays open: show what was saved.
            } else {
                dismiss()
            }
        }
    }

    private func delete() {
        _Concurrency.Task {
            if await model.delete() { close() }
        }
    }

    private func close() {
        if case .inspector(let close) = presentation {
            close()
        } else {
            dismiss()
        }
    }
}

// MARK: - Mac

#if os(macOS)
/// The prototype's Mac detail pane: a header with the Task key, the title, field rows with a label column,
/// then sections for the description, Checklist items, the Calendar and where the Task came from.
private struct MacTaskDetail: View {
    @Bindable var model: TaskDetailModel
    /// Save and close in the header; nil when the sheet's toolbar has them.
    let save: (() -> Void)?
    let close: (() -> Void)?
    let delete: () -> Void

    private static let inset: CGFloat = 14
    private static let projectHint =
        "Changing the Project gives the Task a new Task key; the old one stays as an alias."

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.small) {
                    TextField("Title", text: $model.title, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(TextRole.title2.font.weight(.bold))
                        .padding(.top, Spacing.large)
                    fields
                    sections
                }
                .padding(.horizontal, Self.inset)
                .padding(.bottom, Spacing.xLarge)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(ColorRole.background.color)
    }

    private var header: some View {
        HStack(spacing: Spacing.medium) {
            if let key = model.details?.task.key.description {
                TaskKeyLabel(key)
            }
            if let aliases = model.aliasesText {
                Text("also \(aliases)")
                    .font(TextRole.caption.font)
                    .foregroundStyle(ColorRole.textSecondary.color)
                    .lineLimit(1)
            }
            Spacer(minLength: Spacing.xSmall)
            Button("Move to Trash", role: .destructive, action: delete)
                .foregroundStyle(ColorRole.danger.color)
                .disabled(model.details == nil)
                .help("Deleted Tasks go to Trash, where you can restore them.")
            if let save {
                Button("Save", action: save)
                    .buttonStyle(.borderedProminent)
                    .disabled(model.details == nil)
            }
            if let close {
                Button("Close", systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .controlSize(.small)
        .padding(.horizontal, Self.inset)
        .padding(.vertical, Spacing.mediumPlus)
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            FieldRow("Status") {
                Picker("Status", selection: $model.statusID) {
                    ForEach(model.statuses) { status in
                        Text(status.name).tag(Optional(status.id))
                    }
                }
                .labelsHidden()
            }
            FieldRow("Project", hint: Self.projectHint) {
                Picker("Project", selection: $model.projectID) {
                    Text("None").tag(Project.ID?.none)
                    ForEach(model.projects) { project in
                        Text("\(project.name) (\(project.key))").tag(Optional(project.id))
                    }
                }
                .labelsHidden()
            }
            FieldRow("Priority") {
                Picker("Priority", selection: $model.priority) {
                    Text("None").tag(Priority?.none)
                    ForEach(Priority.allCases, id: \.self) { priority in
                        Text(priority.name).tag(Optional(priority))
                    }
                }
                .labelsHidden()
            }
            FieldRow("Deadline") {
                OptionalDateField("Deadline", isOn: $model.hasDeadline, date: $model.deadlineDate)
            }
            FieldRow("Planned date", hint: "You get a notification on the morning of that day.") {
                OptionalDateField("Planned date", isOn: $model.hasPlannedDate, date: $model.plannedDate)
            }
            if let note = model.details?.note {
                FieldRow("From Note") {
                    Label(note.title, systemImage: "note.text")
                }
            }
        }
    }

    @ViewBuilder private var sections: some View {
        SectionHeader("Description").padding(.top, Spacing.medium)
        TextField("Add a description", text: $model.descriptionText, axis: .vertical)
            .lineLimit(3...10)
            .textFieldStyle(.roundedBorder)
        SectionHeader("Checklist", trailing: model.details?.task.checklistProgress?.description)
            .padding(.top, Spacing.medium)
        ChecklistRows(model: model)
        if let key = model.lastPromotedTaskKey {
            Text("Promoted to Task \(key) in Backlog.")
                .font(TextRole.caption.font)
                .foregroundStyle(ColorRole.textSecondary.color)
        }
        TaskEventsSection(model: model, commands: model.commands)
            .padding(.top, Spacing.medium)
        if let captureSource = model.captureSource {
            CaptureSourceSection(source: captureSource)
                .padding(.top, Spacing.medium)
        }
        if let message = model.errorMessage {
            Text(message).foregroundStyle(ColorRole.danger.color)
        }
    }
}

/// A day that can be unset: a checkbox, and the date picker while it is ticked.
private struct OptionalDateField: View {
    let title: String
    @Binding var isOn: Bool
    @Binding var date: Date

    init(_ title: String, isOn: Binding<Bool>, date: Binding<Date>) {
        self.title = title
        _isOn = isOn
        _date = date
    }

    var body: some View {
        HStack(spacing: Spacing.small) {
            Toggle(title, isOn: $isOn).labelsHidden()
            if isOn {
                DatePicker(title, selection: $date, displayedComponents: .date)
                    .labelsHidden()
            } else {
                Text("None").foregroundStyle(ColorRole.textSecondary.color)
            }
        }
    }
}
#endif

// MARK: - iPhone

#if os(iOS)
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
        guard let task = model.details?.task else { return false }
        return model.statuses.first { $0.id == task.statusID }?.category.isClosed ?? false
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
#endif
