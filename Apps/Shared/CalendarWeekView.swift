import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The Calendar's week view: the Events of all the user's calendars, colored by calendar.
/// The Mac shows a grid of seven days by hour; the iPhone one day of the week at a time.
struct CalendarWeekView: View {
    @State private var model: CalendarWeekModel
    @Environment(AppNavigator.self) private var navigator: AppNavigator?

    init(commands: CommandLayer, calendarStore: any CalendarStore = AppDependencies.calendarStore) {
        _model = State(initialValue: CalendarWeekModel(commands: commands, calendarStore: calendarStore))
    }

    var body: some View {
        VStack(spacing: 0) {
            WeekNavigationBar(model: model)
            ColorRole.separator.color.frame(height: 1)
            if let missingAccess = model.missingAccess {
                CalendarAccessView(authorization: missingAccess) { _ = await model.requestAccess() }
            } else {
                if let message = model.errorMessage {
                    Text(message)
                        .font(TextRole.callout.font)
                        .foregroundStyle(ColorRole.danger.color)
                        .padding(Spacing.medium)
                }
                #if os(macOS)
                WeekGridView(model: model)
                #else
                DayTimelineView(model: model)
                #endif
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
        .focusedSceneValue(\.calendarNavigation, model.editing == nil && model.pendingMove == nil ? navigation : nil)
        .eventEditor($model.editing, commands: model.commands, calendars: Array(model.calendarsByID.values)) {
            await model.refresh()
        }
        .recurrenceSpanDialog(
            "Move “\(model.pendingMove?.event.title ?? "")”?",
            presenting: $model.pendingMove
        ) { move, span in
            _Concurrency.Task { await model.move(move.event, to: move.start, span: span) }
        }
    }
}

extension CalendarWeekView {
    /// The Go menu's Calendar items for this view.
    private var navigation: CalendarNavigation {
        let model = model
        return CalendarNavigation(
            unit: "Week",
            showToday: { _Concurrency.Task { await model.showThisWeek() } },
            showPrevious: { _Concurrency.Task { await model.showPreviousWeek() } },
            showNext: { _Concurrency.Task { await model.showNextWeek() } }
        )
    }
}

/// The week's header: on the Mac the week's dates, on the iPhone its month (as the prototype's Day view).
private struct WeekNavigationBar: View {
    let model: CalendarWeekModel

    var body: some View {
        CalendarHeader(
            title: title,
            unit: "Week",
            calendars: Array(model.calendarsByID.values),
            canCreateEvents: model.canCreateEvents,
            showPrevious: { _Concurrency.Task { await model.showPreviousWeek() } },
            showToday: { _Concurrency.Task { await model.showThisWeek() } },
            showNext: { _Concurrency.Task { await model.showNextWeek() } },
            newEvent: { model.newEventOnShownDay() }
        )
    }

    private var title: String {
        #if os(macOS)
        let lastDay = model.week.days.last?.start ?? model.week.start
        return (model.week.start..<lastDay).formatted(.interval.day().month(.abbreviated).year())
        #else
        return model.week.start.formatted(.dateTime.month(.wide).year())
        #endif
    }
}

#if os(macOS)
/// The Mac week grid (prototype `weekView`): day headers with today in a red circle, an all-day row and
/// seven columns of hours with today's column tinted and the now line across it.
private struct WeekGridView: View {
    let model: CalendarWeekModel
    @State private var targetedDay: CalendarDay.ID?
    private let timeline = CalendarTimeline(hourHeight: CalendarTimeline.macHourHeight)
    private let layout = CalendarLayout.for(.mac)

    var body: some View {
        let days = model.days
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                Color.clear.frame(width: layout.hourLabelWidth, height: 1)
                ForEach(days, id: \.day.id) { entry in
                    dayHeader(entry.day, allDay: entry.schedule.allDay)
                }
            }
            ColorRole.separator.color.frame(height: 1)
            ScrollViewReader { proxy in
                ScrollView {
                    HStack(alignment: .top, spacing: 0) {
                        hourLabels
                        ForEach(days, id: \.day.id) { entry in
                            dayColumn(entry.day, entry.schedule)
                        }
                    }
                }
                .onAppear { proxy.scrollTo(8, anchor: .top) }
            }
        }
        .background(ColorRole.background.color)
    }

    private func dayHeader(_ day: CalendarDay, allDay: [Event]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.tiny) {
            HStack(spacing: Spacing.xSmall) {
                Text(day.start.formatted(.dateTime.weekday(.abbreviated)))
                    .font(TextRole.callout.font)
                    .foregroundStyle(ColorRole.textSecondary.color)
                CalendarDayNumber(
                    day.start.formatted(.dateTime.day()),
                    style: CalendarDayNumberStyle(isToday: isToday(day), isInMonth: true, platform: .mac),
                    diameter: layout.weekDayNumberDiameter,
                    font: isToday(day) ? TextRole.body.font : TextRole.title3.font
                )
            }
            ForEach(allDay) { event in
                EventBlock(
                    title: event.shownTitle, isRecurring: event.isRecurring, calendarColor: model.color(of: event)
                )
                    .frame(height: layout.allDayEventHeight)
                    .onTapGesture { model.edit(event) }
                    .help(event.title)
            }
        }
        .padding(.horizontal, Spacing.medium)
        .padding(.vertical, Spacing.small)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var hourLabels: some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { hour in
                Text(hour == 0 ? "" : "\(hour):00")
                    .font(TextRole.caption2.font.monospacedDigit())
                    .foregroundStyle(ColorRole.textTertiary.color)
                    .padding(.trailing, layout.hourLabelGap)
                    .frame(width: layout.hourLabelWidth, height: timeline.hourHeight, alignment: .topTrailing)
                    .offset(y: -layout.hourLabelLift)
                    .id(hour)
            }
        }
    }

    private func dayColumn(_ day: CalendarDay, _ schedule: DaySchedule) -> some View {
        let today = isToday(day)
        let surface: ColorRole = today ? .todayColumn : .background
        return GeometryReader { geometry in
            let column = geometry.size.width
            ZStack(alignment: .topLeading) {
                hourLines(line: today ? .todayColumnLine : .hourLine)
                    .contentShape(Rectangle())
                .onTapGesture(count: 2) { location in
                    if model.canCreateEvents { model.newEvent(at: time(at: location.y, on: day)) }
                }
                ForEach(schedule.timed) { timed in
                    EventBlock(
                        title: timed.event.shownTitle,
                        detail: timed.event.shownTimeSpan,
                        isRecurring: timed.event.isRecurring,
                        calendarColor: model.color(of: timed.event),
                        surface: surface
                    )
                    .frame(width: layout.eventWidth(laneCount: timed.laneCount, columnWidth: column))
                    .frame(height: height(of: timed))
                    .onTapGesture { model.edit(timed.event) }
                    .help(timed.event.title)
                    .draggable(EventDragToken(timed.event.ref).text)
                    .offset(
                        x: layout.eventX(lane: timed.lane, laneCount: timed.laneCount, columnWidth: column),
                        y: CGFloat(timed.startMinute) * timeline.hourHeight / 60
                    )
                }
                if today {
                    TimelineView(.everyMinute) { context in
                        if let offset = timeline.nowLineOffset(now: context.date, onDayStarting: day.start) {
                            NowLine().offset(y: offset - CalendarLayout.nowLineThickness / 2)
                        }
                    }
                }
            }
        }
        .frame(height: timeline.dayHeight)
        .background(targetedDay == day.id ? ColorRole.calendarDropTarget.color : surface.color)
        .dropDestination(for: String.self) { items, location in
            // The Event starts where it is dropped, on the 15-minute mark above the pointer.
            guard let ref = items.first.flatMap(EventDragToken.init(text:))?.ref,
                  let event = model.events.first(where: { $0.ref == ref }) else { return false }
            _Concurrency.Task { await model.move(event, to: time(at: location.y, on: day)) }
            return true
        } isTargeted: { isTargeted in
            if isTargeted { targetedDay = day.id } else if targetedDay == day.id { targetedDay = nil }
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .leading) { ColorRole.hourLine.color.frame(width: 1) }
    }

    private func hourLines(line: ColorRole) -> some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { _ in
                Rectangle()
                    .fill(.clear)
                    .frame(height: timeline.hourHeight)
                    .overlay(alignment: .bottom) { line.color.frame(height: 1) }
            }
        }
    }

    /// The time at `height` in a day column, rounded down to 15 minutes.
    private func time(at height: CGFloat, on day: CalendarDay) -> Date {
        let minute = min(max(Int(height / timeline.hourHeight * 60) / 15 * 15, 0), 24 * 60 - 15)
        return Calendar.current.date(byAdding: .minute, value: minute, to: day.start) ?? day.start
    }

    private func height(of timed: TimedEvent) -> CGFloat {
        layout.eventHeight(spanning: CGFloat(timed.endMinute - timed.startMinute) * timeline.hourHeight / 60)
    }

    private func isToday(_ day: CalendarDay) -> Bool {
        day.interval.contains(Date())
    }
}
#endif

/// What an Event chip carries while dragged in the week grid: its `EventRef` as JSON text.
struct EventDragToken {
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
