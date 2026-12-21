import OrganaiserCore
import OrganaiserDesign
import SwiftUI

#if os(iOS)
/// The iPhone day view (prototype `phoneCalendar`, Day): a strip of the week's days, the selected day's
/// date and its hours with the Event blocks and the now line.
struct DayTimelineView: View {
    let model: CalendarWeekModel
    @State private var selectedDay: Date?
    private let timeline = CalendarTimeline(hourHeight: CalendarTimeline.iPhoneHourHeight)
    private let layout = CalendarLayout.for(.iPhone)

    var body: some View {
        let days = model.days
        let selected = selectedEntry(in: days)
        VStack(spacing: 0) {
            weekStrip(days, selected: selected?.day)
            if let selected {
                Text(selected.day.start.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                    .font(TextRole.subheadline.font.weight(.semibold))
                    .foregroundStyle(ColorRole.text.color)
                    .padding(.horizontal, Spacing.xLarge)
                    .padding(.vertical, Spacing.medium)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .top) { ColorRole.separator.color.frame(height: 0.5) }
                    .overlay(alignment: .bottom) { ColorRole.separator.color.frame(height: 0.5) }
                ForEach(selected.schedule.allDay) { event in
                    Button { model.edit(event) } label: {
                        EventBlock(
                            title: event.shownTitle, isRecurring: event.isRecurring,
                            calendarColor: model.color(of: event)
                        )
                    }
                    .buttonStyle(.plain)
                    .frame(height: layout.allDayEventHeight)
                    .padding(.leading, layout.eventLeading)
                    .padding(.trailing, Spacing.tiny)
                    .padding(.top, Spacing.xSmall)
                }
                ScrollViewReader { proxy in
                    ScrollView {
                        hours(of: selected.day, selected.schedule)
                            .padding(.top, Spacing.medium)
                            .padding(.trailing, Spacing.medium)
                    }
                    .onAppear { proxy.scrollTo(8, anchor: .top) }
                }
            }
        }
        .background(ColorRole.background.color)
        .onChange(of: model.week.start) { selectedDay = nil }
    }

    private func weekStrip(_ days: [(day: CalendarDay, schedule: DaySchedule)], selected: CalendarDay?) -> some View {
        HStack(spacing: 0) {
            ForEach(days, id: \.day.id) { entry in
                let isToday = entry.day.interval.contains(Date())
                Button {
                    selectedDay = entry.day.start
                } label: {
                    VStack(spacing: layout.weekStripGap) {
                        Text(entry.day.start.formatted(.dateTime.weekday(.narrow)))
                            .font(TextRole.caption2.font)
                            .foregroundStyle(ColorRole.textSecondary.color)
                        CalendarDayNumber(
                            entry.day.start.formatted(.dateTime.day()),
                            style: CalendarDayNumberStyle(
                                isToday: isToday, isSelected: entry.day.id == selected?.id, isInMonth: true,
                                platform: .iPhone
                            ),
                            diameter: layout.weekDayNumberDiameter,
                            font: TextRole.title3.font
                        )
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(entry.day.start.formatted(date: .complete, time: .omitted))
                .accessibilityAddTraits(entry.day.id == selected?.id ? .isSelected : [])
            }
        }
        .padding(.horizontal, Spacing.medium)
        .padding(.bottom, Spacing.medium)
    }

    private func hours(of day: CalendarDay, _ schedule: DaySchedule) -> some View {
        GeometryReader { geometry in
            let column = geometry.size.width
            ZStack(alignment: .topLeading) {
                ForEach(0..<24, id: \.self) { hour in
                    HStack(alignment: .top, spacing: layout.hourLabelGap) {
                        Text(hour == 0 ? "" : "\(hour):00")
                            .font(TextRole.caption2.font.monospacedDigit())
                            .foregroundStyle(ColorRole.textTertiary.color)
                            .frame(width: layout.hourLabelWidth - layout.hourLabelGap, alignment: .trailing)
                            .offset(y: -layout.hourLabelLift)
                        ColorRole.separator.color.frame(height: 0.5)
                    }
                    .offset(y: CGFloat(hour) * timeline.hourHeight)
                    .id(hour)
                }
                ForEach(schedule.timed) { timed in
                    Button { model.edit(timed.event) } label: {
                        EventBlock(
                            title: timed.event.shownTitle,
                            detail: timed.event.shownTimeSpan,
                            isRecurring: timed.event.isRecurring,
                            calendarColor: model.color(of: timed.event)
                        )
                    }
                    .buttonStyle(.plain)
                    .frame(width: layout.eventWidth(laneCount: timed.laneCount, columnWidth: column))
                    .frame(height: height(of: timed))
                    .offset(
                        x: layout.eventX(lane: timed.lane, laneCount: timed.laneCount, columnWidth: column),
                        y: CGFloat(timed.startMinute) * timeline.hourHeight / 60
                    )
                }
                TimelineView(.everyMinute) { context in
                    if let offset = timeline.nowLineOffset(now: context.date, onDayStarting: day.start) {
                        NowLine(showsDot: true)
                            .padding(.leading, layout.nowLineLeading)
                            .offset(y: offset - CalendarLayout.nowLineThickness / 2)
                    }
                }
            }
        }
        .frame(height: timeline.dayHeight)
    }

    private func height(of timed: TimedEvent) -> CGFloat {
        layout.eventHeight(spanning: CGFloat(timed.endMinute - timed.startMinute) * timeline.hourHeight / 60)
    }

    /// The tapped day if it is in the shown week, else today if shown, else the week's first day.
    private func selectedEntry(
        in days: [(day: CalendarDay, schedule: DaySchedule)]
    ) -> (day: CalendarDay, schedule: DaySchedule)? {
        if let selectedDay, let entry = days.first(where: { $0.day.start == selectedDay }) { return entry }
        return days.first { $0.day.interval.contains(Date()) } ?? days.first
    }
}
#endif
