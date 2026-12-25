import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The panel of an Event (prototype `.panel`): its title, and every value as an icon with text that is changed in its
/// place. There is no Save: a value is saved when its field is left.
struct EventPanel: View {
    @Bindable var model: EventPanelModel
    /// Whether a field of the panel has the keyboard.
    var isTyping: Binding<Bool> = .constant(false)
    /// Shows the calendars to choose from; nil shows them in a menu.
    var pickCalendar: (() -> Void)?
    /// Runs before the Task of the Event opens.
    var willOpenTask: () -> Void = {}
    @State private var showsRecurrence = false
    @State private var openedTask: OpenedTask?
    @FocusState private var field: Field?

    fileprivate enum Field { case title, start, end, notes }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                title
                rows
                    .padding(.leading, -Spacing.medium)  // The icons stand under the title.
                if let reason = model.readOnlyReason {
                    Text(reason)
                        .font(TextRole.callout.font)
                        .foregroundStyle(ColorRole.textSecondary.color)
                        .padding(.top, Spacing.medium)
                }
            }
            .padding(.vertical, 18)
            .padding(.horizontal, Spacing.xLarge)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(ColorRole.background.color)
        .onChange(of: field) { left, _ in
            save(left)
            isTyping.wrappedValue = field != nil
        }
        .onDisappear { isTyping.wrappedValue = false }
        .task(id: model.event.linkedTaskID) { await model.loadLinkedTask() }
    }

    private func save(_ field: Field?) {
        switch field {
        case .title: model.saveTitle()
        case .start: model.saveStartTime()
        case .end: model.saveEndTime()
        case .notes: model.saveNotes()
        case nil: break
        }
    }

    private var title: some View {
        TextField("Event title", text: $model.title, axis: .vertical)
            .textFieldStyle(.plain)
            .font(FontSpec(textStyle: .title3, weight: .semibold, macSize: 18).font)
            .foregroundStyle(ColorRole.text.color)
            .focused($field, equals: .title)
            .onSubmit { field = nil }
            .leavesOnEscape($field)
            .disabled(!model.isEditable)
            .frame(minHeight: 30)
            .padding(.bottom, Spacing.large)
    }

    // MARK: The values

    @ViewBuilder private var rows: some View {
        days
        if !model.event.isAllDay { times }
        calendar
        value { AppIcon(model.event.isAllDay ? "checkmark.square" : "square") } label: { Text("All day") } action: {
            model.setAllDay(!model.event.isAllDay)
        }
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(model.event.isAllDay ? "On" : "Off")
        value { AppIcon("repeat") } label: { Text(recurrence).lineLimit(2) } action: { showsRecurrence = true }
            .popover(isPresented: $showsRecurrence, arrowEdge: .leading) {
                RecurrenceEditor(draft: $model.recurrence)
                    .onDisappear { model.saveRecurrence() }
            }
        if let task = model.linkedTask {
            Button { open(task) } label: {
                AppIcon(.task)
                Text(verbatim: "\(task.key) \(task.title)").truncationMode(.tail)
            }
            .buttonStyle(PanelRowButtonStyle())
            .help("Open the Task this Event was scheduled for")
            .opensTask($openedTask, commands: model.commands)
        }
        notes
        if model.isEditable {
            value { AppIcon(.trash) } label: { Text("Delete") } action: { model.delete() }
                .help("\(AppAction.deleteEvent.title) (⌘⌫)")
        }
    }

    private func open(_ task: OrganaiserCore.Task) {
        willOpenTask()
        openedTask = OpenedTask(id: task.id)
    }

    private func value(
        @ViewBuilder icon: () -> some View, @ViewBuilder label: () -> some View, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            icon()
            label()
        }
        .buttonStyle(PanelRowButtonStyle())
        .disabled(!model.isEditable)
    }

    private var days: some View {
        HStack(spacing: 0) {
            value { AppIcon(.calendar) } label: { Text(model.startDayName) } action: { model.openDayMenu() }
                .popover(isPresented: showsDayMenu(.start), arrowEdge: .leading) { dayMenu }
                .help("\(AppAction.changeEventDate.name) (D)")
            if let last = model.endDayName {
                value { EmptyView() } label: { Text("– \(last)") } action: { model.openDayMenu(for: .end) }
                    .popover(isPresented: showsDayMenu(.end), arrowEdge: .leading) { dayMenu }
                    .help("The last day")
                    .padding(.leading, -Spacing.large)  // Leaves the room of a space before the dash.
            }
        }
    }

    private func showsDayMenu(_ field: EventPanelModel.DayField) -> Binding<Bool> {
        Binding(
            get: { model.dayMenu != nil && model.dayField == field },
            set: { if !$0, model.dayField == field { model.closeDayMenu() } })
    }

    @ViewBuilder private var dayMenu: some View {
        if let menu = model.dayMenu { PropertyMenu(menu) { model.choose($0) } }
    }

    private var times: some View {
        HStack(spacing: Spacing.xSmall) {
            time("Starts", $model.startTime, .start)
            Text("–")
            time("Ends", $model.endTime, .end)
        }
        .foregroundStyle(ColorRole.textSecondary.color)
        .padding(.leading, 22)  // Under the text of the date.
        .panelRow()
        .disabled(!model.isEditable)
    }

    private func time(_ name: String, _ text: Binding<String>, _ field: Field) -> some View {
        // As wide as what is typed, so that the two times stand together.
        Text(text.wrappedValue.isEmpty ? " " : text.wrappedValue)
            .hidden()
            .overlay(alignment: .leading) {
                TextField(name, text: text, prompt: Text(verbatim: ""))
                    .textFieldStyle(.plain)
                    .focused($field, equals: field)
                    .onSubmit { self.field = nil }
                    .leavesOnEscape($field)
                    .fixedSize()
                #if os(iOS)
                    .keyboardType(.numbersAndPunctuation)
                #endif
            }
    }

    // MARK: Calendar

    @ViewBuilder private var calendar: some View {
        if let pickCalendar {
            value { dot } label: { Text(calendarTitle) } action: { pickCalendar() }
                .help("Move to another calendar")
        } else {
            Menu {
                ForEach(model.writableCalendars) { calendar in
                    Button(calendar.title) { model.move(toCalendar: calendar.id) }
                }
            } label: {
                dot
                Text(calendarTitle)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(PanelRowButtonStyle())
            .disabled(!model.isEditable)
        }
    }

    private var dot: some View {
        CalendarDot(model.calendar?.color ?? .gray, diameter: 10).padding(.horizontal, 3)
    }

    private var calendarTitle: String { model.calendar?.title ?? "Unknown calendar" }

    // MARK: Repetition and notes

    private var recurrence: String {
        let end = model.recurrence.choice != .never && model.recurrence.hasEnd
            ? " until \(model.recurrence.end.formatted(.dateTime.day().month(.abbreviated).year()))" : ""
        return model.recurrence.summary + end
    }

    private var notes: some View {
        HStack(alignment: .top, spacing: 6) {
            AppIcon("text.alignleft").padding(.top, 6)
            ZStack(alignment: .topLeading) {
                // Laid out like the editor, which gets its height from it.
                Text(model.notes + " ").hidden().frame(maxWidth: .infinity, alignment: .leading)
                if model.notes.isEmpty, field != .notes { Text("Notes").allowsHitTesting(false) }
                TextEditor(text: $model.notes)
                    .scrollContentBackground(.hidden)
                    .scrollDisabled(true)
                    .foregroundStyle(ColorRole.text.color)
                    .padding(.horizontal, -5)  // The room the text view keeps beside its text.
                    .focused($field, equals: .notes)
                    .leavesOnEscape($field)
                    .disabled(!model.isEditable)
                    .accessibilityLabel("Notes")
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 6)
        }
        .font(TextRole.body.font)
        .foregroundStyle(ColorRole.textSecondary.color)
        .padding(.horizontal, Spacing.medium)
    }
}

private extension View {
    /// Esc leaves the field, which saves it.
    func leavesOnEscape(_ field: FocusState<EventPanel.Field?>.Binding) -> some View {
        onKeyPress(.escape) {
            field.wrappedValue = nil
            return .handled
        }
    }
}

// MARK: In a sheet

/// An Event whose panel shows over a screen outside the Calendar.
struct EventForm: Identifiable {
    let id = UUID()
    let event: Event

    init(editing event: Event) {
        self.event = event
    }
}

extension View {
    /// Shows the panel of an Event in a sheet while `form` is set. `onFinish` runs after each change.
    func eventEditor(
        _ form: Binding<EventForm?>, commands: CommandLayer, calendars: [CalendarInfo],
        onFinish: @escaping @MainActor () async -> Void
    ) -> some View {
        sheet(item: form) { shown in
            LoneEventSheet(
                event: shown.event, calendars: calendars, commands: commands, onChange: onFinish,
                close: { form.wrappedValue = nil })
        }
    }
}

/// Keeps the model of a panel that belongs to no calendar screen.
private struct LoneEventSheet: View {
    @State private var model: EventPanelModel
    let close: () -> Void

    init(
        event: Event, calendars: [CalendarInfo], commands: CommandLayer,
        onChange: @escaping @MainActor () async -> Void, close: @escaping @MainActor () -> Void
    ) {
        _model = State(initialValue: EventPanelModel(
            event: event, calendars: calendars, commands: commands, onChange: onChange, close: close))
        self.close = close
    }

    var body: some View { EventSheet(model: model, close: close) }
}

/// The panel of an Event in a sheet.
struct EventSheet: View {
    let model: EventPanelModel
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button("Done", action: finish)
                    .keyboardShortcut(.cancelAction)
            }
            .padding([.top, .horizontal], Spacing.xLarge)
            if let message = model.changes.errorMessage { CalendarProblem(message: message) }
            EventPanel(model: model, willOpenTask: willOpenTask)
        }
        .background(ColorRole.background.color)
        .asksAboutRecurringEvents(model.changes)
        #if os(macOS)
        .frame(width: 360, height: 440)
        #else
        .presentationDetents([.medium, .large])
        #endif
        // What is typed is saved while the sheet is there to ask about a recurring Event.
        .interactiveDismissDisabled(model.hasUnsavedText)
        .onDisappear { model.save() }
    }

    /// Saves first: the question about a recurring Event needs the sheet.
    private func finish() {
        model.save()
        if model.changes.question == nil { close() }
    }

    private func willOpenTask() {
        #if os(macOS)
        // The page opens in the window under the sheet.
        finish()
        #endif
    }
}
