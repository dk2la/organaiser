import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The Calendar's month view: the Events of all the user's calendars per day, colored by calendar.
/// The Mac shows titles in each day cell; the iPhone shows colored dots and lists the selected day.
struct CalendarMonthView: View {
    @State private var model: CalendarMonthModel
    @Environment(AppNavigator.self) private var navigator: AppNavigator?

    init(commands: CommandLayer, calendarStore: any CalendarStore = AppDependencies.calendarStore) {
        _model = State(initialValue: CalendarMonthModel(commands: commands, calendarStore: calendarStore))
    }

    var body: some View {
        VStack(spacing: 0) {
            MonthNavigationBar(model: model)
            Divider()
            if let missingAccess = model.missingAccess {
                CalendarAccessView(authorization: missingAccess) { await model.requestAccess() }
            } else {
                if let message = model.errorMessage {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.red)
                        .padding(8)
                }
                MonthGridView(model: model)
            }
        }
        .navigationTitle("Calendar")
        .task { await model.refresh() }
        .task { await model.followChanges() }
        .onAreaRequest(navigator) { navigator in
            // Taken even while the editor is open, so the request does not linger.
            guard navigator.take(.newEvent), model.editing == nil else { return }
            if !model.canCreateEvents { await model.refresh() }
            model.newEventOnShownDay()
        }
        .focusedSceneValue(\.calendarNavigation, model.editing == nil ? navigation : nil)
        .eventEditor($model.editing, commands: model.commands, calendars: Array(model.calendarsByID.values)) {
            await model.refresh()
        }
    }
}

extension CalendarMonthView {
    /// The Go menu's Calendar items for this view.
    private var navigation: CalendarNavigation {
        let model = model
        return CalendarNavigation(
            unit: "Month",
            showToday: { _Concurrency.Task { await model.showThisMonth() } },
            showPrevious: { _Concurrency.Task { await model.showPreviousMonth() } },
            showNext: { _Concurrency.Task { await model.showNextMonth() } }
        )
    }
}

/// The month's name with buttons to the previous, current and next month.
private struct MonthNavigationBar: View {
    let model: CalendarMonthModel

    var body: some View {
        HStack {
            Text(model.month.start.formatted(.dateTime.month(.wide).year())).font(.headline)
            Spacer()
            Button {
                _Concurrency.Task { await model.showPreviousMonth() }
            } label: {
                Label("Previous Month", systemImage: "chevron.left")
            }
            .screenShortcutOutsideTheMac(.showPrevious)
            Button(AppAction.showToday.title) { _Concurrency.Task { await model.showThisMonth() } }
                .screenShortcutOutsideTheMac(.showToday)
            Button {
                _Concurrency.Task { await model.showNextMonth() }
            } label: {
                Label("Next Month", systemImage: "chevron.right")
            }
            .screenShortcutOutsideTheMac(.showNext)
            NewEventButton(isEnabled: model.canCreateEvents) { model.newEventOnShownDay() }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.bordered)
        .padding(.horizontal)
        .padding(.vertical, 8)
    }
}

/// Weekday headers over the grid of days.
private struct MonthGridView: View {
    let model: CalendarMonthModel
    #if os(iOS)
    @State private var selectedDay: Date?
    #endif

    var body: some View {
        let weeks = model.weeks
        #if os(macOS)
        VStack(spacing: 0) {
            weekdayHeader(weeks.first ?? [])
            Divider()
            ForEach(weeks.indices, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(weeks[row], id: \.day.id) { entry in
                        MonthDayCell(day: entry.day, events: entry.events, model: model)
                            .overlay(alignment: .leading) { Divider() }
                    }
                }
                .frame(maxHeight: .infinity)
                Divider()
            }
        }
        #else
        let selected = selectedEntry(in: weeks)
        VStack(spacing: 0) {
            weekdayHeader(weeks.first ?? [])
            ForEach(weeks.indices, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(weeks[row], id: \.day.id) { entry in
                        Button {
                            selectedDay = entry.day.start
                        } label: {
                            MonthDayCell(
                                day: entry.day,
                                events: entry.events,
                                model: model,
                                isSelected: entry.day.id == selected?.day.id
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Divider()
            DayEventList(entry: selected, model: model)
        }
        #endif
    }

    private func weekdayHeader(_ firstWeek: [(day: CalendarDay, events: [Event])]) -> some View {
        HStack(spacing: 0) {
            ForEach(firstWeek, id: \.day.id) { entry in
                Text(entry.day.start.formatted(.dateTime.weekday(.abbreviated)))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 4)
    }

    #if os(iOS)
    /// The tapped day if it is in the grid, else today if shown, else the month's first day.
    private func selectedEntry(
        in weeks: [[(day: CalendarDay, events: [Event])]]
    ) -> (day: CalendarDay, events: [Event])? {
        let days = weeks.flatMap { $0 }
        if let selectedDay, let entry = days.first(where: { $0.day.start == selectedDay }) {
            return entry
        }
        return days.first { $0.day.interval.contains(Date()) }
            ?? days.first { model.month.contains($0.day) }
    }
    #endif
}

/// One day of the month grid: the day number and its Events (titles on the Mac, dots on the iPhone).
private struct MonthDayCell: View {
    let day: CalendarDay
    let events: [Event]
    let model: CalendarMonthModel
    var isSelected = false

    private var isToday: Bool { day.interval.contains(Date()) }
    private var isInMonth: Bool { model.month.contains(day) }

    var body: some View {
        #if os(macOS)
        VStack(alignment: .leading, spacing: 2) {
            Text(day.start.formatted(.dateTime.day()))
                .font(.subheadline.weight(isToday ? .bold : .regular))
                .foregroundStyle(isToday ? Color.accentColor : (isInMonth ? Color.primary : Color.secondary))
            GeometryReader { geometry in
                let visible = visibleCount(fitting: geometry.size.height)
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(events.prefix(visible)) { event in
                        EventChip(event: event, color: model.color(of: event))
                            .frame(height: chipHeight)
                            .onTapGesture { model.edit(event) }
                    }
                    if events.count > visible {
                        Text("\(events.count - visible) more")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(isInMonth ? Color.clear : Color.secondary.opacity(0.06))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { model.newEvent(on: day.start) }
        #else
        VStack(spacing: 4) {
            Text(day.start.formatted(.dateTime.day()))
                .font(.callout.weight(isToday || isSelected ? .semibold : .regular))
                .foregroundStyle(dayNumberStyle)
                .frame(width: 30, height: 30)
                .background {
                    if isSelected {
                        Circle().fill(isToday ? Color.accentColor : Color.primary)
                    }
                }
            HStack(spacing: 3) {
                ForEach(events.prefix(3)) { event in
                    Circle().fill(Color.calendar(model.color(of: event))).frame(width: 6, height: 6)
                }
            }
            .frame(height: 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(day.start.formatted(date: .complete, time: .omitted)), \(events.count) Events"
        )
        #endif
    }

    #if os(macOS)
    private let chipHeight: CGFloat = 18

    /// How many Event chips fit, keeping a line for "N more" when not all of them do.
    private func visibleCount(fitting height: CGFloat) -> Int {
        let fitting = max(Int((height + 2) / (chipHeight + 2)), 0)
        return events.count <= fitting ? events.count : max(fitting - 1, 0)
    }
    #else
    private var dayNumberStyle: Color {
        if isSelected { return isToday ? .white : Color.systemBackground }
        if isToday { return .accentColor }
        return isInMonth ? .primary : .secondary
    }
    #endif
}

#if os(iOS)
/// The Events of the selected day under the iPhone month grid.
private struct DayEventList: View {
    let entry: (day: CalendarDay, events: [Event])?
    let model: CalendarMonthModel

    var body: some View {
        List {
            if let entry {
                Section(entry.day.start.formatted(.dateTime.weekday(.wide).day().month(.wide))) {
                    if entry.events.isEmpty {
                        Text("No Events").foregroundStyle(.secondary)
                    }
                    ForEach(entry.events) { event in
                        Button {
                            model.edit(event)
                        } label: {
                            HStack(spacing: 10) {
                                Circle().fill(Color.calendar(model.color(of: event))).frame(width: 10, height: 10)
                                Text(time(of: event, on: entry.day))
                                    .font(.callout.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .frame(width: 72, alignment: .leading)
                                Text(event.title.isEmpty ? "New Event" : event.title)
                                    .foregroundStyle(Color.primary)
                            }
                        }
                    }
                    if model.canCreateEvents {
                        Button("New Event on This Day") { model.newEvent(on: entry.day.start) }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable { await model.refresh() }
    }

    private func time(of event: Event, on day: CalendarDay) -> String {
        if event.isAllDay || (event.start <= day.start && event.end >= day.interval.end) { return "All day" }
        return max(event.start, day.start).formatted(date: .omitted, time: .shortened)
    }
}
#endif
