import Foundation
import Observation

/// The Calendar without any UI: the shown week or month with its Events, the highlighted Event and its panel, and the
/// new Event that is being drawn in the grid. Events come from the command layer; only asking for access goes to the
/// calendar store directly, because that is a system prompt and not a command.
@MainActor
@Observable
public final class CalendarModel {
    /// How the Calendar shows Events.
    public enum Mode: String, CaseIterable, Identifiable, Sendable {
        case week, month
        public var id: Self { self }
    }

    public internal(set) var mode: Mode
    public private(set) var week: CalendarWeek
    public private(set) var month: CalendarMonth
    /// The day the iPhone shows, or lists under its month; nil for today or the first one.
    public var selectedDay: Date?

    /// The Events of the shown week or month.
    public private(set) var events: [Event] = []
    /// Every calendar, by title.
    public private(set) var calendars: [CalendarInfo] = []
    /// Set when there are no Events because access was not granted.
    public private(set) var missingAccess: CalendarAuthorization?
    private var loadingError: String?

    /// A time to scroll to: where a key moved the highlight, or where a new Event or one that was found is.
    public struct Reveal: Hashable, Sendable {
        public let date: Date
        /// Tells two requests to scroll to the same time apart.
        let number: Int
    }

    public private(set) var reveal: Reveal?

    /// The Event the keys and the command palette act on.
    public internal(set) var highlightedRef: EventRef?
    /// The panel of the highlighted Event.
    public private(set) var panel: EventPanelModel?
    /// The Event that is being made, before it is in the calendar.
    public internal(set) var newEvent: NewEvent?
    /// Whether the user is writing in the panel or in the new block, where ⌘← and the like are for the text.
    public var isTyping = false
    /// Changes Events and asks about recurring ones.
    public let changes: EventChanges

    /// Shows the user a short message.
    @ObservationIgnored public var notify: @MainActor (String) -> Void = { _ in }
    /// What the keys and the command palette do here.
    @ObservationIgnored public private(set) lazy var actions = CalendarScreenActions(model: self)

    public let commands: CommandLayer
    @ObservationIgnored private let calendarStore: any CalendarStore
    @ObservationIgnored private var defaultCalendarID: String?
    @ObservationIgnored private var refreshing: _Concurrency.Task<Void, Never>?
    @ObservationIgnored private var running: _Concurrency.Task<Void, Never>?
    @ObservationIgnored private var isCreating = false

    public init(commands: CommandLayer, calendarStore: any CalendarStore, mode: Mode = .week) {
        self.commands = commands
        self.calendarStore = calendarStore
        self.mode = mode
        let clock = commands.clock
        week = CalendarWeek(containing: clock.now, timeZone: clock.timeZone, firstWeekday: clock.firstWeekday)
        month = CalendarMonth(containing: clock.now, timeZone: clock.timeZone, firstWeekday: clock.firstWeekday)
        changes = EventChanges(commands: commands)
        changes.onChange = { [weak self] in await self?.changed($0, to: $1) }
        changes.onRefusal = { [weak self] in
            if self?.panel?.event.ref == $0.ref { self?.panel?.revert() }
        }
    }

    var now: Date { commands.clock.now }
    public var timeZone: TimeZone { commands.timeZone }

    // MARK: What it shows

    /// The month, or the one most of the week is in: "December 2026".
    public var title: String {
        let day = mode == .month ? month.start : week.days[3].start
        let style = Date.FormatStyle(date: .omitted, time: .omitted, locale: commands.locale, timeZone: timeZone)
        return day.formatted(style.month(.wide).year())
    }

    /// The days of the week with their Events, and the new one among them.
    public var days: [(day: CalendarDay, schedule: DaySchedule)] {
        let shown = events + (newEvent.map { [$0.event] } ?? [])
        return week.days.map { ($0, $0.schedule(of: shown)) }
    }

    /// The rows of the month; each day with its Events, all-day ones first.
    public var weeks: [[(day: CalendarDay, events: [Event])]] {
        month.weeks.map { week in week.map { ($0, $0.events(of: events)) } }
    }

    public var shownInterval: DateInterval { mode == .week ? week.interval : month.interval }

    public func isToday(_ day: CalendarDay) -> Bool { day.interval.contains(now) && now != day.interval.end }

    public func calendar(of event: Event) -> CalendarInfo? { calendars.first { $0.id == event.calendarID } }

    public func color(of event: Event) -> CalendarColor {
        event.ref == NewEvent.ref ? newEventColor : calendar(of: event)?.color ?? .gray
    }

    /// The color of the calendar new Events go into.
    public var newEventColor: CalendarColor { calendarForNewEvents?.color ?? .gray }

    private var calendarForNewEvents: CalendarInfo? {
        let writable = calendars.filter(\.isWritable)
        return writable.first { $0.id == defaultCalendarID } ?? writable.first
    }

    /// Whether there is a calendar new Events can go into.
    public var canCreateEvents: Bool { missingAccess == nil && calendarForNewEvents != nil }

    public var errorMessage: String? { loadingError ?? changes.errorMessage }

    // MARK: Loading

    /// Loads the Events again. Refreshes run one after the other, so the last one shows what is there.
    public func refresh() async {
        let last = refreshing
        let next = _Concurrency.Task {
            await last?.value
            await load()
        }
        refreshing = next
        await next.value
    }

    private func load() async {
        do {
            let calendars = try await commands.execute(ListCalendars(), as: .user)
            let range = shownInterval
            let events = try await commands.execute(ListEvents(start: range.start, end: range.end), as: .user)
            if !calendars.isEmpty { defaultCalendarID = try? await calendarStore.defaultCalendarID() }
            self.calendars = calendars
            self.events = events
            missingAccess = nil
            loadingError = nil
            if !changes.isChanging { updatePanel() }
        } catch .calendarAccess(let authorization) {
            events = []
            missingAccess = authorization
            loadingError = nil
            closeEverything()
        } catch {
            loadingError = error.localizedDescription
        }
    }

    /// Follows changes from other apps and devices. An Event that is gone takes its panel with it.
    private func updatePanel() {
        if let ref = highlightedRef, let event = events.first(where: { $0.ref == ref }) {
            panel?.accept(event, calendars: calendars)
        } else {
            highlightedRef = nil
            panel = nil
        }
    }

    /// Loads again whenever the calendars change, until the calling task is cancelled.
    public func followChanges() async {
        for await _ in calendarStore.changes() { await refresh() }
    }

    /// Shows the system prompt. False when the user has answered it before: then only the system settings help.
    public func requestAccess() async -> Bool {
        guard missingAccess == .notDetermined else { return false }
        do {
            _ = try await calendarStore.requestAccess()
        } catch {
            loadingError = error.localizedDescription
        }
        await refresh()
        return true
    }

    private func changed(_ event: Event, to changed: Event?) async {
        if highlightedRef == event.ref || highlightedRef == nil, let changed {
            // The Event may have another identity now, and may have left the week.
            if highlightedRef != nil { highlightedRef = changed.ref }
            panel?.accept(changed)
            if panel != nil, !shows(changed) { place(at: changed.start) }
        }
        if changed == nil, highlightedRef == event.ref { closeEverything() }
        await refresh()
        if changed == nil { notify("Event deleted") }
    }

    private func shows(_ event: Event) -> Bool {
        let interval = shownInterval
        return event.start < interval.end && (event.end > interval.start || event.start >= interval.start)
    }

    // MARK: Going to other days

    public func show(_ mode: Mode) async {
        guard mode != self.mode else { return }
        await leaveNewEvent()
        // The day the user looks at stays in sight.
        let day = highlighted?.start ?? (shownInterval.contains(now) ? now : anchor)
        self.mode = mode
        place(at: day)
        await refresh()
    }

    private var anchor: Date { mode == .week ? week.start : month.start }

    public func showToday() async { await go(to: now) }

    public func showPrevious() async { await go(to: mode == .week ? week.previous.start : month.previous.start) }

    public func showNext() async { await go(to: mode == .week ? week.next.start : month.next.start) }

    private func go(to date: Date) async {
        await leaveNewEvent()
        let before = shownInterval
        place(at: date)
        selectedDay = nil
        if shownInterval != before { close() }
        await refresh()
    }

    /// Shows the week and the month of `date`.
    private func place(at date: Date) {
        week = CalendarWeek(containing: date, timeZone: week.timeZone, firstWeekday: week.firstWeekday)
        month = CalendarMonth(containing: date, timeZone: month.timeZone, firstWeekday: month.firstWeekday)
    }

    /// Goes to the days of an Event that was found and opens it.
    public func show(_ event: Event) async {
        await leaveNewEvent()
        close()
        place(at: event.start)
        selectedDay = Day(containing: event.start, in: timeZone).start(in: timeZone)
        await refresh()
        if let shown = events.first(where: { $0.ref == event.ref }) {
            open(shown)
            reveal(shown.start)
        } else if missingAccess == nil {
            notify("The Event is no longer here.")
        }
    }

    // MARK: The highlighted Event and its panel

    public var highlighted: Event? { highlightedRef.flatMap { ref in events.first { $0.ref == ref } } }

    func canChange(_ event: Event) -> Bool { calendar(of: event)?.isWritable ?? false }

    /// Highlights the Event and shows its panel.
    public func open(_ event: Event) {
        guard event.ref != NewEvent.ref else { return }
        highlightedRef = event.ref
        guard panel?.event.ref != event.ref else { return }
        panel?.save()
        panel = EventPanelModel(event: event, calendars: calendars, changes: changes, commands: commands)
    }

    public func closePanel() {
        panel?.save()
        panel = nil
    }

    /// Closes the panel and highlights nothing, as a click beside the Events does.
    public func close() {
        closePanel()
        highlightedRef = nil
    }

    func reveal(_ date: Date) { reveal = Reveal(date: date, number: (reveal?.number ?? 0) + 1) }

    private func closeEverything() {
        panel = nil
        highlightedRef = nil
        newEvent = nil
    }

    /// Escape: the new block, then the panel, then the highlight. False when there is nothing to leave.
    func leave() -> Bool {
        if newEvent != nil {
            cancelNewEvent()
        } else if panel != nil {
            closePanel()
        } else if highlightedRef != nil {
            highlightedRef = nil
        } else {
            return false
        }
        return true
    }

    // MARK: Moving and undoing

    /// Moves an Event that was dropped at a new start.
    public func move(_ event: Event, to start: Date) {
        guard event.start != start else { return }
        if canChange(event) { changes.change(event, .move(start)) } else { notify(readOnlyReason(event)) }
    }

    func readOnlyReason(_ event: Event) -> String {
        CommandError.calendarReadOnly(calendar(of: event)?.title ?? "Unknown").localizedDescription
    }

    public func undo() async {
        let notice = await changes.undo()
        await refresh()
        notify(notice)
    }

    // MARK: Making a new Event

    /// The block follows the pointer over a day, between two heights given in minutes after midnight.
    public func drag(on day: CalendarDay, from first: Double, to last: Double) {
        guard canCreateEvents, !isCreating else { return }
        if newEvent == nil { close() }
        startBlock(on: day, NewEvent.minutes(from: first, to: last), isDragged: true)
    }

    /// The pointer let go: what is shorter than half an hour was no choice of a length and takes an hour.
    public func endDrag(on day: CalendarDay, from first: Double, to last: Double) {
        guard newEvent?.isDragged == true else { return }
        let minutes = NewEvent.minutes(from: first, to: last)
        startBlock(on: day, minutes.count < 30 ? NewEvent.hour(from: minutes.lowerBound) : minutes)
    }

    /// An hour at a height of the day, given in minutes after midnight.
    public func startNewEvent(on day: CalendarDay, at minute: Double) {
        guard canCreateEvents, !isCreating else { return }
        close()
        startBlock(on: day, NewEvent.hour(from: NewEvent.minutes(from: minute, to: minute).lowerBound))
    }

    /// An hour on the day of `date`: from the next full hour today, from 9:00 on another day.
    public func startNewEvent(on date: Date) {
        guard canCreateEvents, !isCreating else { return }
        close()
        selectedDay = Day(containing: date, in: timeZone).start(in: timeZone)
        let start = NewEvent.start(on: date, now: now, in: timeZone)
        newEvent = NewEvent(start: start, end: start.addingTimeInterval(3600), title: newEvent?.title ?? "")
        reveal(start)
    }

    /// A click on a day of the month: starts a new Event there, unless the click leaves something else.
    public func click(on day: CalendarDay) async {
        if let new = newEvent, !new.title.trimmed.isEmpty {
            await leaveNewEvent()
        } else if panel != nil {
            close()
        } else {
            startNewEvent(on: day.start)
        }
    }

    /// The same today, or on the first shown day while today is out of sight.
    public func startNewEvent() async {
        if calendars.isEmpty { await refresh() }
        if missingAccess == nil, calendarForNewEvents == nil { notify("There is no calendar you can add Events to.") }
        startNewEvent(on: shownInterval.contains(now) ? now : anchor)
    }

    private func startBlock(on day: CalendarDay, _ minutes: Range<Int>, isDragged: Bool = false) {
        let date = Day(containing: day.start, in: timeZone)
        let end = minutes.upperBound == 24 * 60
            ? day.interval.end : date.date(atMinute: minutes.upperBound, in: timeZone)
        newEvent = NewEvent(
            start: date.date(atMinute: minutes.lowerBound, in: timeZone), end: end, title: newEvent?.title ?? "",
            isDragged: isDragged)
    }

    /// Return: creates the Event in the default calendar and shows its panel. The block stays until it is there.
    public func createNewEvent() async {
        guard let new = newEvent, !new.isDragged, !isCreating else { return }
        isCreating = true
        let title = new.title.trimmed
        let created = await changes.create(CreateEvent(
            calendarID: nil, title: title.isEmpty ? Event.untitled : title, start: new.start, end: new.end))
        if created != nil { await refresh() }
        isCreating = false
        guard let created else { return }
        newEvent = nil
        if let shown = events.first(where: { $0.ref == created.ref }) { open(shown) }
    }

    /// Escape: creates nothing.
    public func cancelNewEvent() { newEvent = nil }

    /// What is typed in the new Event's block.
    public var newEventTitle: String {
        get { newEvent?.title ?? "" }
        set { newEvent?.title = newValue }
    }

    /// The field of the title was left some other way. A title that is typed is not lost.
    public func leaveNewEvent() async {
        guard let new = newEvent else { return }
        if new.title.trimmed.isEmpty { cancelNewEvent() } else { await createNewEvent() }
    }

    // MARK: Running what a key asks for

    /// Runs something slow for a key; one after the other.
    func run(_ action: @escaping @MainActor () async -> Void) {
        let last = running
        running = _Concurrency.Task {
            await last?.value
            await action()
        }
    }

    /// Waits until everything that was asked for is done and shown.
    public func settle() async {
        await running?.value
        await changes.settle()
        await refreshing?.value
    }
}
