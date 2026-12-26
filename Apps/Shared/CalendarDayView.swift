#if os(iOS)
import OrganaiserCore
import OrganaiserDesign
import SwiftUI
import UIKit

/// The iPhone's day: a strip of the week's days, the selected day's date and its hours with the Events and the now
/// line. A long press on the hours makes a new Event, which follows the finger until it lifts.
struct DayTimelineView: View {
    let model: CalendarModel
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
                    Button { model.open(event) } label: {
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
                    .onAppear { proxy.scrollTo(CalendarLayout.firstShownHour, anchor: .top) }
                    .onChange(of: model.reveal) {
                        guard let date = model.reveal?.date else { return }
                        proxy.scrollTo(Calendar.current.component(.hour, from: date), anchor: .center)
                    }
                }
            }
        }
        .background(ColorRole.background.color)
    }

    private func weekStrip(_ days: [(day: CalendarDay, schedule: DaySchedule)], selected: CalendarDay?) -> some View {
        HStack(spacing: 0) {
            ForEach(days, id: \.day.id) { entry in
                Button {
                    model.selectedDay = entry.day.start
                } label: {
                    VStack(spacing: layout.weekStripGap) {
                        Text(entry.day.start.formatted(.dateTime.weekday(.narrow)))
                            .font(TextRole.caption2.font)
                            .foregroundStyle(ColorRole.textSecondary.color)
                        CalendarDayNumber(
                            entry.day.start.formatted(.dateTime.day()),
                            style: CalendarDayNumberStyle(
                                isToday: model.isToday(entry.day), isSelected: entry.day.id == selected?.id,
                                isInMonth: true, platform: .iPhone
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
                VStack(spacing: 0) {
                    ForEach(0..<24, id: \.self) { hour in
                        HStack(alignment: .top, spacing: layout.hourLabelGap) {
                            Text(hour == 0 ? "" : "\(hour):00")
                                .font(TextRole.caption2.font.monospacedDigit())
                                .foregroundStyle(ColorRole.textTertiary.color)
                                .frame(width: layout.hourLabelWidth - layout.hourLabelGap, alignment: .trailing)
                                .offset(y: -layout.hourLabelLift)
                            ColorRole.separator.color.frame(height: 0.5)
                        }
                        .frame(height: timeline.hourHeight, alignment: .top)
                        .id(hour)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { _Concurrency.Task { await model.leaveNewEvent() } }
                .gesture(LongPressDrag { phase, first, last in
                    switch phase {
                    case .changed: model.drag(on: day, from: minute(at: first), to: minute(at: last))
                    case .ended: model.endDrag(on: day, from: minute(at: first), to: minute(at: last))
                    case .cancelled: model.cancelNewEvent()
                    }
                })
                .accessibilityAction(named: AppAction.newEvent.title) { model.startNewEvent(on: day.start) }
                ForEach(schedule.timed) { timed in
                    block(timed)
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

    @ViewBuilder
    private func block(_ timed: TimedEvent) -> some View {
        if timed.event.ref == NewEvent.ref {
            EventBlock(detail: timed.event.shownTimeSpan, isHighlighted: true, calendarColor: model.newEventColor) {
                NewEventTitle(model: model)
            }
        } else {
            Button { model.open(timed.event) } label: {
                EventBlock(
                    title: timed.event.shownTitle, detail: timed.event.shownTimeSpan,
                    isRecurring: timed.event.isRecurring, calendarColor: model.color(of: timed.event)
                )
            }
            .buttonStyle(.plain)
        }
    }

    private func minute(at height: CGFloat) -> Double { Double(height / timeline.hourHeight * 60) }

    private func height(of timed: TimedEvent) -> CGFloat {
        layout.eventHeight(spanning: CGFloat(timed.endMinute - timed.startMinute) * timeline.hourHeight / 60)
    }

    /// The tapped day if it is in the shown week, else today if shown, else the week's first day.
    private func selectedEntry(
        in days: [(day: CalendarDay, schedule: DaySchedule)]
    ) -> (day: CalendarDay, schedule: DaySchedule)? {
        if let selected = model.selectedDay, let entry = days.first(where: { $0.day.start == selected }) {
            return entry
        }
        return days.first { model.isToday($0.day) } ?? days.first
    }
}

/// A long press and what the finger does after it. The system's own recognizer lets the hours scroll until the press is
/// long enough, which a SwiftUI gesture in a scroll view does not.
private struct LongPressDrag: UIGestureRecognizerRepresentable {
    enum Phase { case changed, ended, cancelled }

    /// Gets the heights where the press began and where the finger is.
    let action: (Phase, _ first: CGFloat, _ last: CGFloat) -> Void

    final class Coordinator {
        var first: CGFloat = 0
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        UILongPressGestureRecognizer()
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        let height = context.converter.localLocation.y
        switch recognizer.state {
        case .began:
            context.coordinator.first = height
            action(.changed, height, height)
        case .changed: action(.changed, context.coordinator.first, height)
        case .ended: action(.ended, context.coordinator.first, height)
        case .cancelled, .failed: action(.cancelled, context.coordinator.first, height)
        default: break
        }
    }
}
#endif
