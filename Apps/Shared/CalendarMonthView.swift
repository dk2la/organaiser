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
            CalendarHeader(
                title: model.month.start.formatted(.dateTime.month(.wide).year()),
                unit: "Month",
                calendars: Array(model.calendarsByID.values),
                canCreateEvents: model.canCreateEvents,
                showPrevious: { _Concurrency.Task { await model.showPreviousMonth() } },
                showToday: { _Concurrency.Task { await model.showThisMonth() } },
                showNext: { _Concurrency.Task { await model.showNextMonth() } },
                newEvent: { model.newEventOnShownDay() }
            )
            ColorRole.separator.color.frame(height: 1)
            if let missingAccess = model.missingAccess {
                CalendarAccessView(authorization: missingAccess) { await model.requestAccess() }
            } else {
                if let message = model.errorMessage {
                    Text(message)
                        .font(TextRole.callout.font)
                        .foregroundStyle(ColorRole.danger.color)
                        .padding(Spacing.medium)
                }
                MonthGridView(model: model)
            }
        }
        #if os(iOS)
        .navigationTitle("Calendar")
        #endif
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

/// Weekday headers over the grid of days (prototype `monthView`; iPhone: the Month view's grid and the
/// selected day's agenda).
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
            ColorRole.separator.color.frame(height: 1)
            ForEach(weeks.indices, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(weeks[row], id: \.day.id) { entry in
                        MonthDayCell(day: entry.day, events: entry.events, model: model)
                            .overlay(alignment: .leading) { ColorRole.hourLine.color.frame(width: 1) }
                    }
                }
                .frame(maxHeight: .infinity)
                .overlay(alignment: .bottom) { ColorRole.hourLine.color.frame(height: 1) }
            }
        }
        .background(ColorRole.background.color)
        #else
        let selected = selectedEntry(in: weeks)
        VStack(spacing: 0) {
            weekdayHeader(weeks.first ?? [])
            VStack(spacing: 0) {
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
                    .overlay(alignment: .top) { ColorRole.separatorSecondary.color.frame(height: 0.5) }
                }
            }
            .padding(.horizontal, Spacing.medium)
            .padding(.bottom, Spacing.medium)
            ColorRole.separator.color.frame(height: 0.5)
            DayEventList(entry: selected, model: model)
        }
        .background(ColorRole.background.color)
        #endif
    }

    private func weekdayHeader(_ firstWeek: [(day: CalendarDay, events: [Event])]) -> some View {
        HStack(spacing: 0) {
            ForEach(firstWeek, id: \.day.id) { entry in
                #if os(macOS)
                Text(entry.day.start.formatted(.dateTime.weekday(.abbreviated)))
                    .font(TextRole.subheadline.font)
                    .foregroundStyle(ColorRole.textSecondary.color)
                    .padding(.horizontal, Spacing.medium)
                    .frame(maxWidth: .infinity, alignment: .leading)
                #else
                Text(entry.day.start.formatted(.dateTime.weekday(.narrow)))
                    .font(TextRole.caption2.font)
                    .foregroundStyle(ColorRole.textSecondary.color)
                    .frame(maxWidth: .infinity)
                #endif
            }
        }
        .padding(.vertical, Spacing.xSmall)
        #if os(iOS)
        .padding(.horizontal, Spacing.medium)
        #endif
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

/// One day of the month grid: the day number and its Events (rows with calendar dots on the Mac, dots on
/// the iPhone). Days outside the month have a dimmed number, today a red circle.
private struct MonthDayCell: View {
    let day: CalendarDay
    let events: [Event]
    let model: CalendarMonthModel
    var isSelected = false

    private let layout = CalendarLayout.for(.current)

    private var isToday: Bool { day.interval.contains(Date()) }
    private var isInMonth: Bool { model.month.contains(day) }

    private var numberStyle: CalendarDayNumberStyle {
        CalendarDayNumberStyle(isToday: isToday, isSelected: isSelected, isInMonth: isInMonth, platform: .current)
    }

    var body: some View {
        #if os(macOS)
        VStack(alignment: .leading, spacing: Spacing.tiny) {
            CalendarDayNumber(
                day.start.formatted(.dateTime.day()), style: numberStyle,
                diameter: layout.monthDayNumberDiameter, font: TextRole.callout.font
            )
            GeometryReader { geometry in
                let visible = visibleCount(fitting: geometry.size.height)
                VStack(alignment: .leading, spacing: Spacing.tiny) {
                    ForEach(events.prefix(visible)) { event in
                        eventRow(event)
                            .onTapGesture { model.edit(event) }
                    }
                    if events.count > visible {
                        Text("+\(events.count - visible) more")
                            .foregroundStyle(ColorRole.textSecondary.color)
                            .frame(height: layout.monthEventRowHeight)
                    }
                }
                .font(TextRole.subheadline.font)
            }
        }
        .padding(.horizontal, Spacing.small)
        .padding(.vertical, Spacing.xSmall)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { model.newEvent(on: day.start) }
        #else
        VStack(spacing: Spacing.tiny) {
            CalendarDayNumber(
                day.start.formatted(.dateTime.day()), style: numberStyle,
                diameter: layout.monthDayNumberDiameter, font: TextRole.body.font
            )
            HStack(spacing: Spacing.tiny) {
                ForEach(events.prefix(3)) { event in
                    CalendarDot(model.color(of: event), diameter: layout.monthDotDiameter)
                }
            }
            .frame(height: layout.monthDotDiameter)
        }
        .frame(maxWidth: .infinity, minHeight: layout.monthCellMinHeight, alignment: .top)
        .padding(.top, Spacing.xSmall)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(day.start.formatted(date: .complete, time: .omitted)), \(events.count) Events"
        )
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        #endif
    }

    #if os(macOS)
    /// One Event in the cell (prototype `.mev`): its calendar's dot, start time and title on one line.
    private func eventRow(_ event: Event) -> some View {
        HStack(spacing: Spacing.xSmall) {
            CalendarDot(model.color(of: event), diameter: layout.monthDotDiameter)
            Text(rowText(event))
                .foregroundStyle(ColorRole.text.color)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .frame(height: layout.monthEventRowHeight)
        .contentShape(Rectangle())
        .help(event.title)
    }

    private func rowText(_ event: Event) -> String {
        guard !event.isAllDay, event.start >= day.start else { return event.shownTitle }
        return "\(event.start.formatted(date: .omitted, time: .shortened)) \(event.shownTitle)"
    }

    /// How many Event rows fit, keeping a line for "+N more" when not all of them do.
    private func visibleCount(fitting height: CGFloat) -> Int {
        let fitting = max(Int((height + Spacing.tiny) / (layout.monthEventRowHeight + Spacing.tiny)), 0)
        return events.count <= fitting ? events.count : max(fitting - 1, 0)
    }
    #endif
}

#if os(iOS)
/// The selected day's agenda under the iPhone month grid (prototype `.pev`): a bar in the calendar's
/// color, the title and "time · calendar".
private struct DayEventList: View {
    let entry: (day: CalendarDay, events: [Event])?
    let model: CalendarMonthModel

    var body: some View {
        List {
            if let entry {
                Section {
                    if entry.events.isEmpty {
                        Text("No Events").foregroundStyle(ColorRole.textSecondary.color)
                    }
                    ForEach(entry.events) { event in
                        Button {
                            model.edit(event)
                        } label: {
                            row(event, on: entry.day)
                        }
                        .buttonStyle(.plain)
                    }
                    if model.canCreateEvents {
                        Button("New Event on This Day") { model.newEvent(on: entry.day.start) }
                    }
                } header: {
                    Text(entry.day.start.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        .font(TextRole.subheadline.font.weight(.semibold))
                        .foregroundStyle(ColorRole.textSecondary.color)
                }
            }
        }
        .listStyle(.plain)
        .refreshable { await model.refresh() }
    }

    private func row(_ event: Event, on day: CalendarDay) -> some View {
        HStack(alignment: .top, spacing: Spacing.mediumPlus) {
            RoundedRectangle(cornerRadius: CalendarLayout.agendaBarWidth / 2)
                .fill(Color.calendar(model.color(of: event)))
                .frame(width: CalendarLayout.agendaBarWidth)
            VStack(alignment: .leading, spacing: Spacing.tiny) {
                HStack(spacing: Spacing.xSmall) {
                    Text(event.shownTitle).fontWeight(.semibold)
                    if event.isRecurring {
                        Image(systemName: "repeat").accessibilityLabel("Recurring")
                    }
                }
                .foregroundStyle(ColorRole.text.color)
                Text(detail(of: event, on: day))
                    .font(TextRole.subheadline.font)
                    .foregroundStyle(ColorRole.textSecondary.color)
            }
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
    }

    private func detail(of event: Event, on day: CalendarDay) -> String {
        let calendar = model.calendarsByID[event.calendarID]?.title
        let time = event.isAllDay || (event.start <= day.start && event.end >= day.interval.end)
            ? "All day" : event.shownTimeSpan
        return [time, calendar].compactMap { $0 }.joined(separator: " · ")
    }
}
#endif
