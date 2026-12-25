import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// What the Event editor shows: a new Event or the values of an existing one.
struct EventForm: Identifiable {
    let id = UUID()
    /// The Event being edited; nil for a new Event.
    let event: Event?
    var calendarID: String
    var title: String
    var start: Date
    /// For an all-day Event, the last day (the Event itself ends at midnight after it).
    var end: Date
    var isAllDay: Bool
    var notes: String
    var repeatChoice: RepeatChoice
    /// Every `interval` days, weeks, months or years.
    var interval: Int
    /// The days of a weekly Event.
    var weekdays: Set<Weekday>
    var hasRepeatEnd: Bool
    /// No occurrence starts after this moment.
    var repeatEnd: Date

    /// A new one-hour Event starting at `start`.
    init(newAt start: Date, calendarID: String) {
        event = nil
        self.calendarID = calendarID
        title = ""
        self.start = start
        end = start.addingTimeInterval(3600)
        isAllDay = false
        notes = ""
        repeatChoice = .never
        interval = 1
        weekdays = [Weekday(of: start)]
        hasRepeatEnd = false
        repeatEnd = Self.endOfDay(Calendar.current.date(byAdding: .month, value: 1, to: start) ?? start)
    }

    init(editing event: Event) {
        self.event = event
        calendarID = event.calendarID
        title = event.title
        start = event.start
        end = event.isAllDay ? event.end.addingTimeInterval(-1) : event.end
        isAllDay = event.isAllDay
        notes = event.notes ?? ""
        let recurrence = event.recurrence
        repeatChoice = recurrence.map { .every($0.frequency) } ?? (event.isRecurring ? .custom : .never)
        interval = recurrence?.interval ?? 1
        weekdays = Set(recurrence?.weekdays ?? [Weekday(of: event.start)])
        hasRepeatEnd = recurrence?.end != nil
        let monthLater = Calendar.current.date(byAdding: .month, value: 1, to: start) ?? start
        repeatEnd = recurrence?.end ?? Self.endOfDay(monthLater)
    }

    /// How the Event repeats as set in the form; nil for "Never" and "Custom".
    var recurrence: Recurrence? {
        guard case .every(let frequency) = repeatChoice else { return nil }
        let days = frequency == .weekly ? Weekday.allCases.filter(weekdays.contains) : nil
        return Recurrence(
            frequency: frequency, interval: interval, weekdays: days, end: hasRepeatEnd ? repeatEnd : nil
        ).normalized(startingAt: start)
    }

    /// The `recurrence` and `repeats` arguments of `UpdateEvent`: both nil when the user did not change
    /// how the Event repeats.
    var recurrenceChange: (recurrence: Recurrence?, repeats: Bool?) {
        guard let event else { return (recurrence, nil) }
        switch repeatChoice {
        case .custom: return (nil, nil)
        case .never: return event.isRecurring ? (nil, false) : (nil, nil)
        case .every:
            let unchanged = recurrence == event.recurrence?.normalized(startingAt: event.start)
            return unchanged ? (nil, nil) : (recurrence, nil)
        }
    }

    /// True when saving changes how the Event repeats (which applies to all future occurrences).
    var changesRecurrence: Bool {
        let change = recurrenceChange
        return change.recurrence != nil || change.repeats != nil
    }

    /// Whether the user changed the Event in the form.
    var hasChanges: Bool {
        guard let event else { return true }
        let saved = EventForm(editing: event)
        return title != saved.title || calendarID != saved.calendarID || notes != saved.notes
            || start != saved.start || end != saved.end || isAllDay != saved.isAllDay || changesRecurrence
    }

    private static func endOfDay(_ date: Date) -> Date {
        let calendar = Calendar.current
        let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) ?? date
        return nextDay.addingTimeInterval(-1)
    }

    /// Start and end as the calendar stores them: an all-day Event runs from midnight to midnight.
    var times: (start: Date, end: Date) {
        guard isAllDay else { return (start, end) }
        let calendar = Calendar.current
        let firstDay = calendar.startOfDay(for: start)
        let lastDay = max(calendar.startOfDay(for: end), firstDay)
        return (firstDay, calendar.date(byAdding: .day, value: 1, to: lastDay) ?? lastDay)
    }
}

/// The start for a new Event on `day`: the next full hour if `day` is today, otherwise 9:00.
func newEventStart(on day: Date, now: Date = Date()) -> Date {
    let calendar = Calendar.current
    if calendar.isDate(day, inSameDayAs: now) {
        let hour = calendar.component(.hour, from: now)
        let next = calendar.date(bySettingHour: min(hour + 1, 23), minute: 0, second: 0, of: now)
        return next ?? now
    }
    return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
}

/// Creates or edits an Event (title, calendar, time, notes) and deletes it. Runs the commands itself as
/// the user; `onFinish` runs after a change so the calendar view can refresh.
struct EventEditorView: View {
    let commands: CommandLayer
    /// All calendars; only writable ones are offered for the Event.
    let calendars: [CalendarInfo]
    let onFinish: () async -> Void
    @State var form: EventForm
    @State private var errorMessage: String?
    @State private var isConfirmingDelete = false
    /// Set while asking which occurrences of a recurring Event a save or delete applies to.
    @State private var spanQuestion: SpanQuestion?
    @State private var isWorking = false
    @Environment(\.dismiss) private var dismiss

    private var writableCalendars: [CalendarInfo] {
        calendars.writableByTitle
    }

    /// False for an Event in a read-only calendar: it is shown but cannot be changed.
    private var isEditable: Bool {
        guard let event = form.event else { return true }
        return calendars.first { $0.id == event.calendarID }?.isWritable ?? false
    }

    var body: some View {
        NavigationStack {
            Form {
                FieldRow("Title") {
                    HStack {
                        TextField("Title", text: $form.title, prompt: Text("Event title"))
                            .labelsHidden()
                        if form.event?.isRecurring == true {
                            Pill("Recurring", style: .agent, systemImage: "repeat")
                        }
                    }
                }
                FieldRow("Calendar") {
                    Picker("Calendar", selection: $form.calendarID) {
                        if !isEditable, let event = form.event {
                            Text(calendars.first { $0.id == event.calendarID }?.title ?? "Unknown")
                                .tag(event.calendarID)
                        }
                        ForEach(writableCalendars) { calendar in
                            Label {
                                Text(calendar.title)
                            } icon: {
                                Image(systemName: "circle.fill").foregroundStyle(Color.calendar(calendar.color))
                            }
                            .tag(calendar.id)
                        }
                    }
                    .labelsHidden()
                }
                FieldRow("All day") {
                    Toggle("All day", isOn: $form.isAllDay).labelsHidden()
                }
                FieldRow("Starts") {
                    DatePicker("Starts", selection: $form.start, displayedComponents: dateComponents)
                        .labelsHidden()
                        .onChange(of: form.start) { oldValue, newValue in
                            // Moving the start keeps the duration, like in Calendar.
                            form.end = form.end.addingTimeInterval(newValue.timeIntervalSince(oldValue))
                        }
                }
                FieldRow("Ends") {
                    DatePicker("Ends", selection: $form.end, in: form.start..., displayedComponents: dateComponents)
                        .labelsHidden()
                }
                if isEditable {
                    RecurrenceSection(form: $form)
                }
                if let taskID = form.event?.linkedTaskID {
                    EventTaskSection(taskID: taskID, commands: commands, hasChanges: form.hasChanges)
                }
                Section {
                    TextEditor(text: $form.notes)
                        .frame(minHeight: 80)
                } header: {
                    SectionHeader("Notes")
                }
                if !isEditable {
                    Text(CommandError.calendarReadOnly(calendarTitle).localizedDescription)
                        .foregroundStyle(ColorRole.textSecondary.color)
                }
                if let errorMessage {
                    Text(errorMessage).foregroundStyle(ColorRole.danger.color)
                }
                if let event = form.event, isEditable {
                    Button("Delete Event", role: .destructive) {
                        if event.isRecurring { spanQuestion = .delete } else { isConfirmingDelete = true }
                    }
                }
            }
            .formStyle(.grouped)
            .disabled(isWorking)
            .navigationTitle(form.event == nil ? "New Event" : "Edit Event")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(form.event == nil ? "Add" : "Save") {
                        if form.event?.isRecurring == true {
                            spanQuestion = .save
                        } else {
                            run { try await save(span: .thisOccurrence) }
                        }
                    }
                        .disabled(!isEditable || form.title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .confirmationDialog("Delete “\(form.title)”?", isPresented: $isConfirmingDelete) {
                Button("Delete Event", role: .destructive) { run { try await delete(span: .thisOccurrence) } }
            }
            .recurrenceSpanDialog(
                spanQuestion == .delete ? "Delete “\(form.title)”?" : "Save changes to “\(form.title)”?",
                presenting: $spanQuestion,
                role: spanQuestion == .delete ? .destructive : nil,
                allowsThisOccurrence: spanQuestion == .delete || !form.changesRecurrence
            ) { question, span in
                switch question {
                case .save: run { try await save(span: span) }
                case .delete: run { try await delete(span: span) }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 560)
        #endif
    }

    private var dateComponents: DatePickerComponents {
        form.isAllDay ? [.date] : [.date, .hourAndMinute]
    }

    private var calendarTitle: String {
        calendars.first { $0.id == form.calendarID }?.title ?? form.calendarID
    }

    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        isWorking = true
        _Concurrency.Task {
            defer { isWorking = false }
            do {
                try await action()
                await onFinish()
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func save(span: RecurrenceSpan) async throws(CommandError) {
        let times = form.times
        if let event = form.event {
            let change = form.recurrenceChange
            _ = try await commands.execute(
                UpdateEvent(
                    event: event.ref, calendarID: form.calendarID, title: form.title, start: times.start,
                    end: times.end, isAllDay: form.isAllDay, notes: form.notes, span: span,
                    recurrence: change.recurrence, repeats: change.repeats
                ),
                as: .user
            )
        } else {
            _ = try await commands.execute(
                CreateEvent(
                    calendarID: form.calendarID, title: form.title, start: times.start, end: times.end,
                    isAllDay: form.isAllDay, notes: form.notes, recurrence: form.recurrence
                ),
                as: .user
            )
        }
    }

    private func delete(span: RecurrenceSpan) async throws(CommandError) {
        guard let event = form.event else { return }
        try await commands.execute(DeleteEvent(event: event.ref, span: span), as: .user)
    }

    /// What the "this occurrence or all future" question is about.
    private enum SpanQuestion {
        case save
        case delete
    }
}

/// The button that opens the Event editor for a new Event, shown in the Calendar's header.
/// On the Mac its shortcut (⌥⌘N) is the File menu's New Event.
struct NewEventButton: View {
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(AppAction.newEvent.title, systemImage: "plus")
        }
        .screenShortcutOutsideTheMac(.newEvent)
        .disabled(!isEnabled)
        .help(AppAction.newEvent.title)
    }
}

extension View {
    /// Presents the Event editor while `form` is set.
    func eventEditor(
        _ form: Binding<EventForm?>,
        commands: CommandLayer,
        calendars: [CalendarInfo],
        onFinish: @escaping () async -> Void
    ) -> some View {
        sheet(item: form) { form in
            EventEditorView(commands: commands, calendars: calendars, onFinish: onFinish, form: form)
        }
    }
}
