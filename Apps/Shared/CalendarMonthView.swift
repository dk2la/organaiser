import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The month: the weekdays over a grid of days. The Mac shows the titles of the Events in each day, and a click on a
/// day starts a new one there; the iPhone shows dots and lists the Events of the selected day below.
struct MonthGridView: View {
    let model: CalendarModel

    var body: some View {
        let weeks = model.weeks
        #if os(macOS)
        VStack(spacing: 0) {
            weekdayHeader(weeks.first ?? [])
            ForEach(weeks.indices, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(weeks[row], id: \.day.id) { entry in
                        MonthDayCell(day: entry.day, events: entry.events, model: model)
                            .overlay(alignment: .leading) {
                                // Between the days only: the grid has no edge of its own.
                                if entry.day.id != weeks[row].first?.day.id {
                                    ColorRole.hourLine.color.frame(width: 1)
                                }
                            }
                    }
                }
                .frame(maxHeight: .infinity)
                .overlay(alignment: .bottom) {
                    if row != weeks.count - 1 { ColorRole.hourLine.color.frame(height: 1) }
                }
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
                                model.selectedDay = entry.day.start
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
                    .font(TextRole.callout.font)
                    .foregroundStyle(ColorRole.textSecondary.color)
                    .padding(.horizontal, Spacing.medium)
                    .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                #else
                Text(entry.day.start.formatted(.dateTime.weekday(.narrow)))
                    .font(TextRole.caption2.font)
                    .foregroundStyle(ColorRole.textSecondary.color)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Spacing.xSmall)
                #endif
            }
        }
        #if os(macOS)
        .edgeLine(.bottom)
        #else
        .padding(.horizontal, Spacing.medium)
        #endif
    }

    #if os(iOS)
    /// The tapped day if it is in the grid, else today if shown, else the month's first day.
    private func selectedEntry(
        in weeks: [[(day: CalendarDay, events: [Event])]]
    ) -> (day: CalendarDay, events: [Event])? {
        let days = weeks.flatMap { $0 }
        if let selected = model.selectedDay, let entry = days.first(where: { $0.day.start == selected }) {
            return entry
        }
        return days.first { model.isToday($0.day) } ?? days.first { model.month.contains($0.day) }
    }
    #endif
}

/// One day of the month: its number and its Events (rows with calendar dots on the Mac, dots on the iPhone). Days
/// outside the month have a dimmed number, today the red mark.
private struct MonthDayCell: View {
    let day: CalendarDay
    let events: [Event]
    let model: CalendarModel
    var isSelected = false

    private let layout = CalendarLayout.for(.current)

    private var numberStyle: CalendarDayNumberStyle {
        CalendarDayNumberStyle(
            isToday: model.isToday(day), isSelected: isSelected, isInMonth: model.month.contains(day),
            platform: .current)
    }

    var body: some View {
        #if os(macOS)
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            CalendarDayNumber(
                day.start.formatted(.dateTime.day()), style: numberStyle,
                diameter: layout.monthDayNumberDiameter, font: Self.numberFont
            )
            GeometryReader { geometry in
                let shown = shownEvents(fitting: geometry.size.height)
                VStack(alignment: .leading, spacing: Spacing.tiny) {
                    if let new = newEvent { newRow(new) }
                    ForEach(shown) { event in
                        MonthEventRow(model: model, event: event, showsTime: event.start >= day.start)
                    }
                    if events.count > shown.count {
                        Text("+\(events.count - shown.count) more")
                            .foregroundStyle(ColorRole.textTertiary.color)
                            .padding(.horizontal, Spacing.xSmall)
                            .frame(height: layout.monthEventRowHeight)
                    }
                }
                .font(TextRole.callout.font)
            }
        }
        .padding(.horizontal, Spacing.medium)
        .padding(.top, Spacing.small)
        .padding(.bottom, Spacing.tiny)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        .onTapGesture { _Concurrency.Task { await model.click(on: day) } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(day.start.formatted(date: .complete, time: .omitted))
        .accessibilityAction(named: AppAction.newEvent.title) { model.startNewEvent(on: day.start) }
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
    private static let numberFont = FontSpec(textStyle: .callout, weight: .medium).font

    private var newEvent: NewEvent? { model.newEvent.flatMap { day.interval.contains($0.start) ? $0 : nil } }

    private func newRow(_ new: NewEvent) -> some View {
        HStack(spacing: Spacing.xSmall) {
            CalendarDot(model.newEventColor, diameter: layout.monthDotDiameter)
            Text(new.start.clockText()).foregroundStyle(ColorRole.textSecondary.color)
            NewEventTitle(model: model)
        }
        .monthRow(height: layout.monthEventRowHeight, isHighlighted: true)
    }

    /// The Events there is room for, with a line for "+N more" when not all of them fit. The highlighted one is always
    /// among them.
    private func shownEvents(fitting height: CGFloat) -> [Event] {
        let rows = max(Int((height + Spacing.tiny) / (layout.monthEventRowHeight + Spacing.tiny)), 0)
            - (newEvent == nil ? 0 : 1)
        guard events.count > rows else { return events }
        let count = max(rows - 1, 0)
        guard count > 0, let index = events.firstIndex(where: { $0.ref == model.highlightedRef }), index >= count
        else { return Array(events.prefix(count)) }
        return events.prefix(count - 1) + [events[index]]
    }
    #endif
}

#if os(macOS)
/// An Event in a day of the month: its calendar's dot, its start and its title on one line.
private struct MonthEventRow: View {
    let model: CalendarModel
    let event: Event
    /// Not on the days after its first.
    let showsTime: Bool

    var body: some View {
        HStack(spacing: Spacing.xSmall) {
            CalendarDot(model.color(of: event), diameter: CalendarLayout.for(.mac).monthDotDiameter)
            if showsTime, !event.isAllDay {
                Text(event.start.clockText())
                    .foregroundStyle(ColorRole.textSecondary.color)
                    .fixedSize()
            }
            Text(event.shownTitle).truncationMode(.tail)
        }
        .monthRow(
            height: CalendarLayout.for(.mac).monthEventRowHeight, isHighlighted: event.ref == model.highlightedRef)
        .onTapGesture { model.open(event) }
        .help(event.help(in: model.calendar(of: event)))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(event.ref == model.highlightedRef ? [.isButton, .isSelected] : .isButton)
    }
}

private extension View {
    func monthRow(height: CGFloat, isHighlighted: Bool) -> some View {
        lineLimit(1)
            .foregroundStyle(ColorRole.text.color)
            .padding(.horizontal, Spacing.xSmall)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .leading)
            .rowSurface(isOn: isHighlighted, radius: Radius.small)
            .contentShape(Rectangle())
            .padding(.horizontal, -Spacing.xSmall)  // The dots stand under the number.
    }
}
#else
/// The selected day's agenda under the iPhone's month: a bar in the calendar's color, the title and "time · calendar".
private struct DayEventList: View {
    let entry: (day: CalendarDay, events: [Event])?
    let model: CalendarModel

    var body: some View {
        List {
            if let entry {
                Section {
                    if entry.events.isEmpty, model.newEvent == nil {
                        Text("No Events").foregroundStyle(ColorRole.textSecondary.color)
                    }
                    ForEach(entry.events) { event in
                        Button {
                            model.open(event)
                        } label: {
                            row(event, on: entry.day)
                        }
                        .buttonStyle(.plain)
                    }
                    if let new = model.newEvent, entry.day.interval.contains(new.start) {
                        HStack(spacing: Spacing.medium) {
                            CalendarDot(model.newEventColor)
                            NewEventTitle(model: model)
                            Text(new.start.clockText()).foregroundStyle(ColorRole.textSecondary.color)
                        }
                    } else if model.canCreateEvents {
                        Button("New Event on This Day") { model.startNewEvent(on: entry.day.start) }
                    }
                } header: {
                    Text(entry.day.start.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        .font(TextRole.subheadline.font.weight(.semibold))
                        .foregroundStyle(ColorRole.textSecondary.color)
                }
                .listRowBackground(Color.clear)
                .listRowSeparatorTint(ColorRole.separator.color)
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
        let time = event.isAllDay || (event.start <= day.start && event.end >= day.interval.end)
            ? "All day" : event.shownTimeSpan
        return [time, model.calendar(of: event)?.title].compactMap(\.self).joined(separator: " · ")
    }
}
#endif
