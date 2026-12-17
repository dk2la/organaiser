import OrganaiserCore
import SwiftUI

/// A screen whose Proposals can be edited: the Capture screen and a Note's Task Proposals.
@MainActor
protocol ProposalEditing: AnyObject {
    func edit(_ proposal: Proposal, to command: ProposedCommand) async
    func editingChoices() async -> ProposalEditingChoices
}

extension CaptureModel: ProposalEditing {}
extension NoteTasksModel: ProposalEditing {}

/// Edits a pending Proposal before it is confirmed: its type and its fields. Changing the type
/// carries over the shared fields (title, day, Project, notes). Saving keeps the Proposal pending;
/// confirming it later applies it as edited.
struct ProposalEditor: View {
    let proposal: Proposal
    let model: any ProposalEditing
    /// False for Tasks generated from a Note: they stay Tasks.
    let allowsTypeChange: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var edited: ProposedCommand
    @State private var choices = ProposalEditingChoices()

    init(proposal: Proposal, model: any ProposalEditing, allowsTypeChange: Bool = true) {
        self.proposal = proposal
        self.model = model
        self.allowsTypeChange = allowsTypeChange
        _edited = State(initialValue: proposal.command)
    }

    var body: some View {
        NavigationStack {
            Form {
                if allowsTypeChange {
                    Section {
                        Picker("Type", selection: type) {
                            ForEach(typeChoices, id: \.self) { type in
                                Text(type.name).tag(type)
                            }
                        }
                    } footer: {
                        Text("Changing the type keeps the title, day, Project and notes; other fields are dropped.")
                    }
                }
                fields
            }
            .formStyle(.grouped)
            .navigationTitle("Edit Proposal")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let command = edited
                        _Concurrency.Task {
                            if command != proposal.command { await model.edit(proposal, to: command) }
                            dismiss()
                        }
                    }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 420)
        #endif
        .task { choices = await model.editingChoices() }
    }

    /// The edited type and the types it can change to, in a fixed order.
    private var typeChoices: [ProposalType] {
        ProposalType.allCases.filter { $0 == edited.type || edited.otherTypes.contains($0) }
    }

    private var type: Binding<ProposalType> {
        Binding {
            edited.type
        } set: { newType in
            let today = Day(containing: Date(), in: .current)
            if let changed = edited.changingType(to: newType, today: today, timeZone: .current) {
                edited = changed
            }
        }
    }

    @ViewBuilder private var fields: some View {
        switch edited {
        case .createTask(let command):
            TaskFields(command: Binding { command } set: { edited = .createTask($0) }, projects: choices.projects)
        case .createEvent(let command):
            EventFields(command: Binding { command } set: { edited = .createEvent($0) }, calendars: choices.calendars)
        case .createNote(let command):
            NoteFields(command: Binding { command } set: { edited = .createNote($0) }, projects: choices.projects)
        case .setTaskDeadline(let command):
            Section {
                TextField("Task", text: Binding { command.task } set: {
                    edited = .setTaskDeadline(SetTaskDeadline(task: $0, deadline: command.deadline))
                })
                OptionalDayPicker(title: "Deadline", day: Binding { command.deadline } set: {
                    edited = .setTaskDeadline(SetTaskDeadline(task: command.task, deadline: $0))
                })
            }
        case .setTaskPlannedDate(let command):
            Section {
                TextField("Task", text: Binding { command.task } set: {
                    edited = .setTaskPlannedDate(SetTaskPlannedDate(task: $0, plannedDate: command.plannedDate))
                })
                OptionalDayPicker(title: "Planned date", day: Binding { command.plannedDate } set: {
                    edited = .setTaskPlannedDate(SetTaskPlannedDate(task: command.task, plannedDate: $0))
                })
            }
        case .createProject(let command):
            ProjectFields(command: Binding { command } set: { edited = .createProject($0) })
        }
    }
}

private struct TaskFields: View {
    @Binding var command: CreateTask
    let projects: [Project]

    var body: some View {
        Section {
            TextField("Title", text: $command.title)
            ProjectPicker(projectKey: $command.projectKey, projects: projects)
            OptionalDayPicker(title: "Deadline", day: $command.deadline)
            OptionalDayPicker(title: "Planned date", day: $command.plannedDate)
        }
    }
}

private struct EventFields: View {
    @Binding var command: CreateEvent
    let calendars: [CalendarInfo]

    var body: some View {
        Section {
            TextField("Title", text: $command.title)
            Toggle("All day", isOn: allDay)
            if command.isAllDay {
                DatePicker("First day", selection: firstDay, displayedComponents: .date)
                DatePicker("Last day", selection: lastDay, in: command.start..., displayedComponents: .date)
            } else {
                DatePicker("Starts", selection: $command.start)
                DatePicker("Ends", selection: $command.end, in: command.start...)
            }
            Picker("Calendar", selection: $command.calendarID) {
                Text("Default for new Events").tag(String?.none)
                ForEach(calendars) { calendar in
                    Text(calendar.title).tag(String?.some(calendar.id))
                }
            }
            TextField("Notes", text: Binding { command.notes ?? "" } set: { command.notes = $0.isEmpty ? nil : $0 },
                      axis: .vertical)
                .lineLimit(2...6)
        }
    }

    private var allDay: Binding<Bool> {
        Binding {
            command.isAllDay
        } set: { isAllDay in
            let first = Day(containing: command.start, in: .current)
            command.isAllDay = isAllDay
            if isAllDay {
                command.start = first.start(in: .current)
                command.end = first.adding(days: 1).start(in: .current)
            } else {
                command.start = first.start(in: .current).addingTimeInterval(9 * 3600)
                command.end = command.start.addingTimeInterval(3600)
            }
        }
    }

    /// Keeps the Event's length when its first day moves.
    private var firstDay: Binding<Date> {
        Binding {
            command.start
        } set: { date in
            let days = Calendar.current.dateComponents([.day], from: command.start, to: command.end).day ?? 1
            let first = Day(containing: date, in: .current)
            command.start = first.start(in: .current)
            command.end = first.adding(days: max(days, 1)).start(in: .current)
        }
    }

    /// The end of an all-day Event is midnight after its last day.
    private var lastDay: Binding<Date> {
        Binding {
            Day(containing: command.end, in: .current).adding(days: -1).start(in: .current)
        } set: { date in
            command.end = Day(containing: date, in: .current).adding(days: 1).start(in: .current)
        }
    }
}

private struct NoteFields: View {
    @Binding var command: CreateNote
    let projects: [Project]

    var body: some View {
        Section {
            TextField("Title", text: $command.title)
            ProjectPicker(projectKey: $command.projectKey, projects: projects)
            TextField("Text", text: Binding { command.body ?? "" } set: { command.body = $0.isEmpty ? nil : $0 },
                      axis: .vertical)
                .lineLimit(3...10)
        }
    }
}

private struct ProjectFields: View {
    @Binding var command: CreateProject

    var body: some View {
        Section {
            TextField("Name", text: $command.name)
            TextField("Project key", text: $command.key)
        }
        Section {
            TextField("Starter Tasks", text: starterTasks, axis: .vertical)
                .lineLimit(3...10)
        } footer: {
            Text("One Task per line.")
        }
    }

    private var starterTasks: Binding<String> {
        Binding {
            (command.starterTasks ?? []).joined(separator: "\n")
        } set: { text in
            let titles = text.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            command.starterTasks = titles.isEmpty ? nil : titles
        }
    }
}

/// Only existing Projects: Capture never invents one.
private struct ProjectPicker: View {
    @Binding var projectKey: String?
    let projects: [Project]

    var body: some View {
        Picker("Project", selection: $projectKey) {
            Text("None").tag(String?.none)
            ForEach(projects) { project in
                Text("\(project.name) (\(project.key))").tag(String?.some(project.key))
            }
        }
    }
}

/// A day that can be left out, e.g. a Task's Deadline.
private struct OptionalDayPicker: View {
    let title: String
    @Binding var day: Day?

    var body: some View {
        Toggle(title, isOn: Binding {
            day != nil
        } set: { isOn in
            day = isOn ? Day(containing: Date(), in: .current) : nil
        })
        if let day {
            DatePicker(title, selection: Binding {
                day.start(in: .current)
            } set: {
                self.day = Day(containing: $0, in: .current)
            }, displayedComponents: .date)
            .labelsHidden()
        }
    }
}
