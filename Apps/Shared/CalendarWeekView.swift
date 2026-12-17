import OrganaiserCore
import SwiftUI

/// The Calendar's week view: the Events of all the user's calendars, colored by calendar.
/// The Mac shows a grid of seven days by hour; the iPhone a list of the seven days.
struct CalendarWeekView: View {
    @State private var model: CalendarWeekModel
    @Environment(AppNavigator.self) private var navigator: AppNavigator?

    init(commands: CommandLayer, calendarStore: any CalendarStore = AppDependencies.calendarStore) {
        _model = State(initialValue: CalendarWeekModel(commands: commands, calendarStore: calendarStore))
    }

    var body: some View {
        VStack(spacing: 0) {
            WeekNavigationBar(model: model)
            Divider()
            if let missingAccess = model.missingAccess {
                CalendarAccessView(authorization: missingAccess) { _ = await model.requestAccess() }
            } else {
                if let message = model.errorMessage {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.red)
                        .padding(8)
                }
                #if os(macOS)
                WeekGridView(model: model)
                #else
                WeekListView(model: model)
                #endif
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

/// The week's dates with buttons to the previous, current and next week.
private struct WeekNavigationBar: View {
    let model: CalendarWeekModel

    var body: some View {
        HStack {
            Text(title).font(.headline)
            Spacer()
            Button {
                _Concurrency.Task { await model.showPreviousWeek() }
            } label: {
                Label("Previous Week", systemImage: "chevron.left")
            }
            .screenShortcutOutsideTheMac(.showPrevious)
            Button(AppAction.showToday.title) { _Concurrency.Task { await model.showThisWeek() } }
                .screenShortcutOutsideTheMac(.showToday)
            Button {
                _Concurrency.Task { await model.showNextWeek() }
            } label: {
                Label("Next Week", systemImage: "chevron.right")
            }
            .screenShortcutOutsideTheMac(.showNext)
            NewEventButton(isEnabled: model.canCreateEvents) { model.newEventOnShownDay() }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.bordered)
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private var title: String {
        let lastDay = model.week.days.last?.start ?? model.week.start
        return (model.week.start..<lastDay).formatted(.interval.day().month(.abbreviated).year())
    }
}

/// Why the Calendar is empty and how to grant access. Shared by the week and month views.
struct CalendarAccessView: View {
    let authorization: CalendarAuthorization
    /// Shows the system prompt (only offered while access is not determined).
    let requestAccess: () async -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        ContentUnavailableView {
            Label("No Access to Calendars", systemImage: "calendar.badge.exclamationmark")
        } description: {
            Text(CommandError.calendarAccess(authorization).localizedDescription)
        } actions: {
            switch authorization {
            case .notDetermined:
                Button("Allow Access") { _Concurrency.Task { await requestAccess() } }
                    .buttonStyle(.borderedProminent)
            case .denied:
                Button("Open Settings") {
                    if let url = Self.privacySettingsURL { openURL(url) }
                }
                .buttonStyle(.borderedProminent)
            case .restricted, .granted:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private static var privacySettingsURL: URL? {
        #if os(macOS)
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
        #else
        URL(string: UIApplication.openSettingsURLString)
        #endif
    }
}

extension Color {
    init(_ color: CalendarColor) {
        self.init(.sRGB, red: color.red, green: color.green, blue: color.blue, opacity: color.alpha)
    }
}

/// One Event as a small colored block or row.
struct EventChip: View {
    let event: Event
    let color: CalendarColor
    var showsTime = false

    var body: some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Color(color))
                .frame(width: 3)
            VStack(alignment: .leading, spacing: 0) {
                Text(event.title.isEmpty ? "New Event" : event.title)
                    .font(.caption.weight(.medium))
                    .lineLimit(2)
                if showsTime && !event.isAllDay {
                    Text(event.start.formatted(date: .omitted, time: .shortened))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .padding(.trailing, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(color).opacity(0.18), in: RoundedRectangle(cornerRadius: 4))
        .help(event.title)
    }
}

#if os(macOS)
/// The Mac week grid: day headers, an all-day row and seven columns of hours.
private struct WeekGridView: View {
    let model: CalendarWeekModel
    private let hourHeight: CGFloat = 44
    private let hourLabelWidth: CGFloat = 44

    var body: some View {
        let days = model.days
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Color.clear.frame(width: hourLabelWidth)
                ForEach(days, id: \.day.id) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.day.start.formatted(.dateTime.weekday(.abbreviated).day()))
                            .font(.subheadline.weight(isToday(entry.day) ? .bold : .regular))
                            .foregroundStyle(isToday(entry.day) ? Color.accentColor : Color.primary)
                        ForEach(entry.schedule.allDay) { event in
                            EventChip(event: event, color: model.color(of: event))
                                .frame(height: 20)
                                .onTapGesture { model.edit(event) }
                        }
                    }
                    .padding(4)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
            Divider()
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
    }

    private var hourLabels: some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { hour in
                Text(String(format: "%02d:00", hour))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(width: hourLabelWidth, height: hourHeight, alignment: .topTrailing)
                    .padding(.trailing, 4)
                    .id(hour)
            }
        }
    }

    private func dayColumn(_ day: CalendarDay, _ schedule: DaySchedule) -> some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    ForEach(0..<24, id: \.self) { _ in
                        Rectangle()
                            .fill(.clear)
                            .frame(height: hourHeight)
                            .overlay(alignment: .top) { Divider() }
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { location in
                    if model.canCreateEvents { model.newEvent(at: time(at: location.y, on: day)) }
                }
                ForEach(schedule.timed) { timed in
                    let width = geometry.size.width / CGFloat(timed.laneCount)
                    EventChip(event: timed.event, color: model.color(of: timed.event), showsTime: true)
                        .frame(width: max(width - 2, 0), height: height(of: timed))
                        .onTapGesture { model.edit(timed.event) }
                        .draggable(EventDragToken(timed.event.ref).text)
                        .offset(x: width * CGFloat(timed.lane), y: CGFloat(timed.startMinute) * hourHeight / 60)
                }
            }
        }
        .frame(height: hourHeight * 24)
        .dropDestination(for: String.self) { items, location in
            // The Event starts where it is dropped, on the 15-minute mark above the pointer.
            guard let ref = items.first.flatMap(EventDragToken.init(text:))?.ref,
                  let event = model.events.first(where: { $0.ref == ref }) else { return false }
            _Concurrency.Task { await model.move(event, to: time(at: location.y, on: day)) }
            return true
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .leading) { Divider() }
    }

    /// The time at `height` in a day column, rounded down to 15 minutes.
    private func time(at height: CGFloat, on day: CalendarDay) -> Date {
        let minute = min(max(Int(height / hourHeight * 60) / 15 * 15, 0), 24 * 60 - 15)
        return Calendar.current.date(byAdding: .minute, value: minute, to: day.start) ?? day.start
    }

    private func height(of timed: TimedEvent) -> CGFloat {
        max(CGFloat(timed.endMinute - timed.startMinute) * hourHeight / 60, 18)
    }

    private func isToday(_ day: CalendarDay) -> Bool {
        day.interval.contains(Date())
    }
}
#else
/// The iPhone week: one section per day with its Events.
private struct WeekListView: View {
    let model: CalendarWeekModel

    var body: some View {
        List {
            ForEach(model.days, id: \.day.id) { entry in
                Section(entry.day.start.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))) {
                    if entry.schedule.allDay.isEmpty && entry.schedule.timed.isEmpty {
                        Text("No Events").foregroundStyle(.secondary)
                    }
                    ForEach(entry.schedule.allDay) { event in
                        row(event, time: "All day")
                    }
                    ForEach(entry.schedule.timed) { timed in
                        row(timed.event, time: timed.event.start.formatted(date: .omitted, time: .shortened))
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable { await model.refresh() }
    }

    private func row(_ event: Event, time: String) -> some View {
        Button {
            model.edit(event)
        } label: {
            HStack(spacing: 10) {
                Circle().fill(Color(model.color(of: event))).frame(width: 10, height: 10)
                Text(time)
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 72, alignment: .leading)
                Text(event.title.isEmpty ? "New Event" : event.title)
                    .foregroundStyle(Color.primary)
            }
        }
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
