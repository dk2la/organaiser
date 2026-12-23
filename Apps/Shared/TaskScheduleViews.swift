import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// A Task to show in the Task detail sheet, e.g. one opened from its Event or from a Task link.
struct OpenedTask: Identifiable {
    let id: UUID
}

/// The Task detail's "Calendar" section: the Events the Task was scheduled in (opening one shows the Event
/// editor), dead links for deleted ones, and the "Schedule" action.
struct TaskEventsSection: View {
    let model: TaskDetailModel
    let commands: CommandLayer
    @State private var editing: EventForm?
    @State private var isScheduling = false

    var body: some View {
        Section {
            ForEach(Array(model.linkedEvents.enumerated()), id: \.offset) { _, linked in
                if let event = linked.event {
                    Button {
                        editing = EventForm(editing: event)
                    } label: {
                        LinkedEventRow(title: event.title, start: event.start, end: event.end, isAllDay: event.isAllDay)
                    }
                    .buttonStyle(.borderless)
                    .help("Open the Event")
                } else {
                    HStack {
                        LinkedEventRow(
                            title: linked.link.title, start: linked.link.start, end: linked.link.end, isAllDay: false,
                            isDeleted: true
                        )
                        Button("Remove Link", systemImage: "xmark.circle") {
                            _Concurrency.Task { await model.removeLink(linked.link) }
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("Remove the link to the deleted Event")
                    }
                }
            }
            if let message = model.calendarMessage {
                Text(message).foregroundStyle(ColorRole.textSecondary.color)
            }
            Button("Schedule…", systemImage: "calendar.badge.plus") { isScheduling = true }
                .disabled(!model.canSchedule || model.details == nil)
        } header: {
            SectionHeader("Calendar")
        }
        .eventEditor($editing, commands: commands, calendars: model.calendars) {
            await model.loadEvents()
        }
        .sheet(isPresented: $isScheduling) {
            ScheduleTaskView(title: model.details?.task.title ?? "", calendars: model.calendars) {
                await model.schedule(calendarID: $0, start: $1, end: $2)
            }
        }
    }
}

/// One scheduled Event in the Task detail; a deleted Event shows what it was, struck through.
private struct LinkedEventRow: View {
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    var isDeleted = false

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tiny) {
            Text(title)
                .strikethrough(isDeleted)
                .foregroundStyle((isDeleted ? ColorRole.textSecondary : ColorRole.text).color)
            Text(isDeleted ? "Event deleted (was \(when))" : when)
                .font(TextRole.caption.font)
                .foregroundStyle(ColorRole.textSecondary.color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var when: String {
        if isAllDay { return start.formatted(date: .abbreviated, time: .omitted) }
        let from = start.formatted(date: .abbreviated, time: .shortened)
        return "\(from) – \(end.formatted(date: .omitted, time: .shortened))"
    }
}

/// Asks for a calendar and a time, then creates an Event for the Task (`ScheduleTask`).
struct ScheduleTaskView: View {
    /// The Task's title, which the Event gets.
    let title: String
    let calendars: [CalendarInfo]
    /// Why there is no calendar to choose, if so.
    var message: String?
    /// Creates the Event in this calendar from start to end. Returns the error message, or nil when it did.
    let schedule: (CalendarInfo.ID, Date, Date) async -> String?
    @State private var calendarID = ""
    @State private var start = newEventStart(on: Date())
    @State private var end = newEventStart(on: Date()).addingTimeInterval(3600)
    @State private var errorMessage: String?
    @State private var isWorking = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Text(title)
                    .font(TextRole.headline.font)
                Picker("Calendar", selection: $calendarID) {
                    ForEach(calendars.writableByTitle) { calendar in
                        Label {
                            Text(calendar.title)
                        } icon: {
                            Image(systemName: "circle.fill").foregroundStyle(Color.calendar(calendar.color))
                        }
                        .tag(calendar.id)
                    }
                }
                DatePicker("Starts", selection: $start)
                    .onChange(of: start) { oldValue, newValue in
                        end = end.addingTimeInterval(newValue.timeIntervalSince(oldValue))
                    }
                DatePicker("Ends", selection: $end, in: start...)
                if let errorMessage = errorMessage ?? message {
                    Text(errorMessage).foregroundStyle(ColorRole.danger.color)
                }
            }
            .formStyle(.grouped)
            .disabled(isWorking)
            .navigationTitle("Schedule Task")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Schedule") {
                        isWorking = true
                        _Concurrency.Task {
                            defer { isWorking = false }
                            errorMessage = await schedule(calendarID, start, end)
                            if errorMessage == nil { dismiss() }
                        }
                    }
                    .disabled(calendarID.isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 300)
        #endif
        .onAppear {
            if calendarID.isEmpty { calendarID = calendars.writableByTitle.first?.id ?? "" }
        }
    }
}

/// The Event editor's link back to the Task the Event was scheduled for.
struct EventTaskSection: View {
    let taskID: UUID
    let commands: CommandLayer
    @State private var openedTask: OpenedTask?

    var body: some View {
        Section {
            Button("Open Task", systemImage: "checklist") { openedTask = OpenedTask(id: taskID) }
                .help("Open the Task this Event was scheduled for")
        } header: {
            SectionHeader("Task")
        }
        .sheet(item: $openedTask) { opened in
            TaskDetailView(commands: commands, taskID: opened.id)
        }
    }
}

extension View {
    /// Opens the Task detail for a Task link (`organaiser://task/<id>`), e.g. clicked in another calendar app.
    func opensTaskLinks(commands: CommandLayer) -> some View {
        modifier(TaskLinkOpener(commands: commands))
    }
}

private struct TaskLinkOpener: ViewModifier {
    let commands: CommandLayer
    @State private var openedTask: OpenedTask?

    func body(content: Content) -> some View {
        content
            // Open the link in this window instead of a new one (macOS).
            .handlesExternalEvents(preferring: [TaskLink.scheme], allowing: ["*"])
            .onOpenURL { url in
                if let id = TaskLink.taskID(in: url) { openedTask = OpenedTask(id: id) }
            }
            .sheet(item: $openedTask) { opened in
                TaskDetailView(commands: commands, taskID: opened.id)
            }
    }
}
