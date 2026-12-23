import OrganaiserCore
import OrganaiserDesign
import SwiftUI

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

/// On an item's detail: the Capture it was created from, so the user sees where it came from.
struct CaptureSourceSection: View {
    let source: Capture

    var body: some View {
        Section {
            Text(source.transcript)
                .foregroundStyle(ColorRole.textTranscript.color)
                .textSelection(.enabled)
            LabeledContent("Captured", value: source.createdAt.formatted(date: .abbreviated, time: .shortened))
        } header: {
            SectionHeader("From Capture")
        }
    }
}
