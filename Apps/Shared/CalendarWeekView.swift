#if os(macOS)
import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The Mac's week (prototype `.cal`): the days with today marked, the all-day Events, and seven columns of hours with
/// the now line. A drag over the hours draws a new Event, a double click makes one of an hour.
struct WeekGridView: View {
    let model: CalendarModel
    @State private var position = ScrollPosition(
        y: CGFloat(CalendarLayout.firstShownHour) * CalendarTimeline.macHourHeight)
    private let layout = CalendarLayout.for(.mac)

    var body: some View {
        let days = model.days
        GeometryReader { geometry in
            let narrowest = layout.hourLabelWidth + CalendarLayout.minDayWidth * CGFloat(days.count)
            ScrollView(.horizontal) {
                VStack(spacing: 0) {
                    WeekHeader(model: model, days: days)
                    hours(days)
                }
                .frame(width: max(geometry.size.width, narrowest), height: geometry.size.height)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .scrollIndicators(.never)
        }
        .background(ColorRole.background.color)
    }

    private func hours(_ days: [(day: CalendarDay, schedule: DaySchedule)]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                HStack(alignment: .top, spacing: 0) {
                    HourLabels()
                    ForEach(days, id: \.day.id) { WeekDayColumn(model: model, day: $0.day, schedule: $0.schedule) }
                }
            }
            // A scroller of its own width would push the columns away from their headers.
            .scrollIndicators(.never)
            .scrollPosition($position)
            .onChange(of: model.reveal) {
                guard let date = model.reveal?.date else { return }
                proxy.scrollTo(Calendar.current.component(.hour, from: date))
            }
        }
    }
}

/// `.dh`: the names and numbers of the days, and under them the Events that take the whole day.
private struct WeekHeader: View {
    let model: CalendarModel
    let days: [(day: CalendarDay, schedule: DaySchedule)]
    private let layout = CalendarLayout.for(.mac)

    var body: some View {
        VStack(spacing: 0) {
            row { day, _ in
                HStack(spacing: Spacing.xSmall) {
                    Text(day.start.formatted(.dateTime.weekday(.abbreviated)))
                        .font(TextRole.callout.font)
                        .foregroundStyle(ColorRole.textSecondary.color)
                    CalendarDayNumber(
                        day.start.formatted(.dateTime.day()),
                        style: CalendarDayNumberStyle(isToday: model.isToday(day), isInMonth: true, platform: .mac),
                        diameter: layout.weekDayNumberDiameter, font: Self.numberFont)
                }
                .padding(.horizontal, Spacing.medium)
                .frame(maxWidth: .infinity, minHeight: 35, alignment: .leading)
            }
            if days.contains(where: { !$0.schedule.allDay.isEmpty }) {
                row(label: "all-day") { _, schedule in
                    VStack(spacing: layout.eventGap) {
                        ForEach(schedule.allDay) { event in
                            CalendarEventBlock(model: model, event: event)
                                .frame(height: layout.allDayEventHeight)
                        }
                    }
                    .padding(.leading, layout.eventLeading)
                    .padding(.trailing, layout.eventTrailing)
                    .frame(maxWidth: .infinity)
                }
                .padding(.bottom, Spacing.xSmall)
            }
        }
        .padding(.bottom, 1)
        .edgeLine(.bottom)
    }

    private static let numberFont = FontSpec(textStyle: .callout, weight: .medium).font

    private func row(
        label: String = "", @ViewBuilder cell: @escaping (CalendarDay, DaySchedule) -> some View
    ) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Text(label)
                .font(TextRole.caption2.font)
                .foregroundStyle(ColorRole.textTertiary.color)
                .padding(.top, Spacing.xSmall)
                .padding(.trailing, layout.hourLabelGap)
                .frame(width: layout.hourLabelWidth, alignment: .trailing)
            ForEach(days, id: \.day.id) { entry in
                // The line of the column goes on beside the hours only.
                cell(entry.day, entry.schedule).padding(.leading, label.isEmpty ? 0 : 1)
            }
        }
    }
}

/// `.hr`: each hour on its line. The one at the upper edge is hidden while the edge would cut it.
private struct HourLabels: View {
    private let layout = CalendarLayout.for(.mac)

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { hour in
                Text(hour == 0 ? "" : "\(hour):00")
                    .font(TextRole.caption2.font)
                    .monospacedDigit()
                    .foregroundStyle(ColorRole.textTertiary.color)
                    .visualEffect { content, geometry in
                        content.opacity(geometry.frame(in: .scrollView).minY < 0 ? 0 : 1)
                    }
                    .offset(y: -layout.hourLabelLift)
                    .padding(.trailing, layout.hourLabelGap)
                    .frame(
                        width: layout.hourLabelWidth, height: CalendarTimeline.macHourHeight, alignment: .topTrailing)
                    .id(hour)
            }
        }
    }
}

/// `.col`: the hours of one day with its Events.
private struct WeekDayColumn: View {
    let model: CalendarModel
    let day: CalendarDay
    let schedule: DaySchedule
    @State private var isTargeted = false
    private let timeline = CalendarTimeline(hourHeight: CalendarTimeline.macHourHeight)
    private let layout = CalendarLayout.for(.mac)

    var body: some View {
        GeometryReader { geometry in
            let column = geometry.size.width - 1  // Without the line beside it.
            ZStack(alignment: .topLeading) {
                background
                ForEach(schedule.timed) { timed in
                    block(timed)
                        .frame(
                            width: layout.eventWidth(laneCount: timed.laneCount, columnWidth: column),
                            height: layout.eventHeight(
                                spanning: CGFloat(timed.endMinute - timed.startMinute) * timeline.hourHeight / 60))
                        .offset(
                            x: 1 + layout.eventX(lane: timed.lane, laneCount: timed.laneCount, columnWidth: column),
                            y: CGFloat(timed.startMinute) * timeline.hourHeight / 60)
                }
                if model.isToday(day) {
                    TimelineView(.everyMinute) { context in
                        if let offset = timeline.nowLineOffset(now: context.date, onDayStarting: day.start) {
                            NowLine().padding(.leading, 1).offset(y: offset)
                        }
                    }
                }
            }
        }
        .frame(height: timeline.dayHeight)
        .frame(maxWidth: .infinity)
        .dropDestination(for: String.self) { items, location in
            // The Event starts where it is dropped, on the 15-minute mark above the pointer.
            guard let ref = items.first.flatMap(EventDragToken.init(text:))?.ref,
                  let event = model.events.first(where: { $0.ref == ref }) else { return false }
            model.move(event, to: time(at: location.y))
            return true
        } isTargeted: { isTargeted = $0 }
    }

    /// The lines, and what the pointer does between the Events.
    private var background: some View {
        ZStack(alignment: .topLeading) {
            isTargeted ? ColorRole.trackerHover.color : .clear
            VStack(spacing: 0) {
                ForEach(0..<24, id: \.self) { _ in
                    Color.clear
                        .frame(height: timeline.hourHeight)
                        .overlay(alignment: .top) { ColorRole.hourLine.color.frame(height: 1) }
                }
            }
        }
        .edgeLine(.leading)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { model.drag(on: day, from: minute(at: $0.startLocation.y), to: minute(at: $0.location.y)) }
                .onEnded {
                    model.endDrag(on: day, from: minute(at: $0.startLocation.y), to: minute(at: $0.location.y))
                })
        .gesture(
            SpatialTapGesture(count: 2)
                .onEnded { model.startNewEvent(on: day, at: minute(at: $0.location.y)) }
                .exclusively(before: TapGesture().onEnded {
                    if model.newEvent == nil { model.close() } else {
                        _Concurrency.Task { await model.leaveNewEvent() }
                    }
                }))
        .accessibilityLabel(day.start.formatted(date: .complete, time: .omitted))
        .accessibilityAction(named: AppAction.newEvent.title) { model.startNewEvent(on: day.start) }
    }

    @ViewBuilder
    private func block(_ timed: TimedEvent) -> some View {
        if timed.event.ref == NewEvent.ref {
            EventBlock(
                detail: timed.event.start.clockText(), isHighlighted: model.newEvent?.isDragged == false,
                calendarColor: model.newEventColor
            ) { NewEventTitle(model: model) }
        } else {
            // On the day after its start an Event has no time to show.
            CalendarEventBlock(
                model: model, event: timed.event,
                detail: timed.event.start < day.start ? nil : timed.event.start.clockText()
            )
            .draggable(EventDragToken(timed.event.ref).text)
        }
    }

    private func minute(at height: CGFloat) -> Double { Double(height / timeline.hourHeight * 60) }

    private func time(at height: CGFloat) -> Date {
        let quarter = min(max(Int(minute(at: height)) / 15 * 15, 0), 24 * 60 - 15)
        return Calendar.current.date(
            bySettingHour: quarter / 60, minute: quarter % 60, second: 0, of: day.start) ?? day.start
    }
}

/// An Event in the grid. A click opens its panel.
private struct CalendarEventBlock: View {
    let model: CalendarModel
    let event: Event
    var detail: String?

    var body: some View {
        EventBlock(
            title: event.shownTitle, detail: detail, isRecurring: event.isRecurring,
            isHighlighted: event.ref == model.highlightedRef, calendarColor: model.color(of: event)
        )
        .onTapGesture { model.open(event) }
        .help(event.help(in: model.calendar(of: event)))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(event.ref == model.highlightedRef ? [.isButton, .isSelected] : .isButton)
    }
}

/// What an Event carries while it is dragged in the week: its `EventRef` as JSON text.
private struct EventDragToken {
    let ref: EventRef

    init(_ ref: EventRef) {
        self.ref = ref
    }

    init?(text: String) {
        guard let ref = try? JSONDecoder().decode(EventRef.self, from: Data(text.utf8)) else { return nil }
        self.ref = ref
    }

    var text: String {
        guard let data = try? JSONEncoder().encode(ref) else { return "" }
        return String(bytes: data, encoding: .utf8) ?? ""
    }
}
#endif
